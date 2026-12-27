#include <assert.h>
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <getopt.h>
#include <limits.h>
#include <malloc.h>
#include <math.h>
#include <poll.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include "background-image.h"
#include "cairo_util.h"
#include "log.h"
#include "pool-buffer.h"
#include "wlr-layer-shell-unstable-v1-client-protocol.h"
#include "viewporter-client-protocol.h"
#include "single-pixel-buffer-v1-client-protocol.h"
#include "fractional-scale-v1-client-protocol.h"

/*
 * If `color` is a hexadecimal string of the form 'rrggbb' or '#rrggbb',
 * `*result` will be set to the uint32_t version of the color. Otherwise,
 * return false and leave `*result` unmodified.
 */
static bool parse_color(const char *color, uint32_t *result) {
	if (color[0] == '#') {
		++color;
	}

	int len = strlen(color);
	if (len != 6) {
		return false;
	}
	for (int i = 0; i < len; ++i) {
		if (!isxdigit(color[i])) {
			return false;
		}
	}

	uint32_t val = (uint32_t)strtoul(color, NULL, 16);
	*result = (val << 8) | 0xFF;
	return true;
}

/*
 * swaybg-desktops: several pictures, one per niri desktop.
 *
 * Give -i more than once and every picture is uploaded once, as a stack of
 * subsurfaces. Which one shows is a matter of stacking and cropping, so a
 * switch never decodes or uploads anything again.
 *
 * niri draws this one surface behind every desktop. While it slides from desktop
 * k to k+1 the leaving desktop only shows the rows below a moving line and the
 * arriving one only the rows above it, so splitting the surface at that line
 * gives each desktop its own picture. The line follows niri's workspace-switch
 * spring, which is recomputed here (src/animation/spring.rs, src/layout/monitor.rs).
 *
 * All that is only the fallback. A niri patched with workspace-wallpaper.patch
 * draws, behind each desktop, just the one of our surfaces that belongs to it. Then
 * every picture is a plain layer surface of its own, "wallpaper-<i>-of-<n>", and
 * there is nothing left to do when desktops change.
 *
 * Control socket: $XDG_RUNTIME_DIR/swaybg-desktops.sock, one command per line:
 *   <output> <active id> <id>:<picture> <id>:<picture> ...   desktops, top to bottom
 *   <picture>                                                 show it now, everywhere
 */
#define MAX_PICS 8
#define MAX_DESKS 64
#define MAX_CLIENTS 8
#define WORKSPACE_GAP 0.1 // of the output height, as in niri

struct desks {
	char *output;
	int n, active; // index into ids/pics
	long ids[MAX_DESKS];
	int pics[MAX_DESKS];
	double from, start; // spring from `from` to `active`, started at `start` seconds
	struct wl_list link;
};

struct client {
	int fd;
	size_t len;
	char buf[4096];
};

struct swaybg_state {
	struct wl_registry *registry;
	bool niri_asked, niri_picks; // niri draws each desktop's own picture
	struct wl_subcompositor *subcompositor;
	struct wl_list desks; // struct desks::link
	int listen_fd;
	struct client clients[MAX_CLIENTS];
	double damping, stiffness, lead;
	struct wl_display *display;
	struct wl_compositor *compositor;
	struct wl_shm *shm;
	struct zwlr_layer_shell_v1 *layer_shell;
	struct wp_viewporter *viewporter;
	struct wp_single_pixel_buffer_manager_v1 *single_pixel_buffer_manager;
	struct wp_fractional_scale_manager_v1 *fract_scale_manager;
	struct wl_list configs;  // struct swaybg_output_config::link
	struct wl_list outputs;  // struct swaybg_output::link
	struct wl_list images;   // struct swaybg_image::link
	bool run_display;
};

struct swaybg_image {
	struct wl_list link;
	const char *path;
	bool load_required;
};

struct swaybg_output_config {
	char *output;
	const char *image_path;
	struct swaybg_image *image;
	const char *paths[MAX_PICS]; // every -i given
	struct swaybg_image *images[MAX_PICS];
	int n_images;
	enum background_mode mode;
	uint32_t color;
	struct wl_list link;
};

struct picture {
	struct wl_surface *surface;
	struct wl_subsurface *subsurface;
	struct wp_viewport *viewport;
	int rows; // logical rows shown, from the top
	uint32_t buffer_width, buffer_height; // 1x1 for a plain colour
};

struct swaybg_output {
	int picture; // which one this is, if niri picks; there is one swaybg_output for each
	struct picture pics[MAX_PICS]; // used when the config has several images
	struct wl_surface *topmost, *under; // the two highest in the stack
	struct wl_callback *frame;
	double committed_at;
	uint32_t wl_name;
	struct wl_output *wl_output;
	char *name;
	char *identifier;

	struct swaybg_state *state;
	struct swaybg_output_config *config;

	struct wl_surface *surface;
	struct zwlr_layer_surface_v1 *layer_surface;
	struct wp_viewport *viewport;
	struct wp_fractional_scale_v1 *fract_scale;

	uint32_t width, height;
	int32_t scale;
	uint32_t pref_fract_scale;

	uint32_t configure_serial;
	bool dirty, needs_ack;
	// dimensions of the wl_buffer attached to the wl_surface
	uint32_t buffer_width, buffer_height;

	struct wl_list link;
};

// Create a wl_buffer with the specified dimensions and content
static struct wl_buffer *draw_buffer(const struct swaybg_output *output,
		cairo_surface_t *surface, uint32_t buffer_width, uint32_t buffer_height) {
	uint32_t bg_color = output->config->color ? output->config->color : 0x000000ff;

	if (buffer_width == 1 && buffer_height == 1 &&
			output->config->mode == BACKGROUND_MODE_SOLID_COLOR &&
			output->state->single_pixel_buffer_manager) {
		// create and return single pixel buffer
		uint8_t r8 = (bg_color >> 24) & 0xFF;
		uint8_t g8 = (bg_color >> 16) & 0xFF;
		uint8_t b8 = (bg_color >> 8) & 0xFF;
		uint32_t f = 0xFFFFFFFF / 0xFF; // division result is an integer
		uint32_t r32 = r8 * f;
		uint32_t g32 = g8 * f;
		uint32_t b32 = b8 * f;
		return wp_single_pixel_buffer_manager_v1_create_u32_rgba_buffer(
			output->state->single_pixel_buffer_manager,
			r32, g32, b32, 0xFFFFFFFF);
	}


	struct pool_buffer buffer;
	if (!create_buffer(&buffer, output->state->shm,
			buffer_width, buffer_height, WL_SHM_FORMAT_XRGB8888)) {
		return NULL;
	}

	cairo_t *cairo = buffer.cairo;
	cairo_set_source_u32(cairo, bg_color);
	cairo_paint(cairo);

	if (surface) {
		render_background_image(cairo, surface,
			output->config->mode, buffer_width, buffer_height);
	}

	// return wl_buffer for caller to use and destroy
	struct wl_buffer *wl_buf = buffer.buffer;
	buffer.buffer = NULL;
	destroy_buffer(&buffer);
	return wl_buf;
}

#define FRACT_DENOM 120

// Return the size of the buffer that should be attached to this output
static void get_buffer_size(const struct swaybg_output *output,
		uint32_t *buffer_width, uint32_t *buffer_height) {
	if (output->config->mode == BACKGROUND_MODE_SOLID_COLOR &&
			output->state->viewporter) {
		*buffer_width = 1;
		*buffer_height = 1;
	} else if (output->pref_fract_scale && output->state->viewporter) {
		// rounding mode is 'round half up'
		*buffer_width = (output->width * output->pref_fract_scale +
			FRACT_DENOM / 2) / FRACT_DENOM;
		*buffer_height = (output->height * output->pref_fract_scale +
			FRACT_DENOM / 2) / FRACT_DENOM;
	} else {
		*buffer_width = output->width * output->scale;
		*buffer_height = output->height * output->scale;
	}
}

static void render_frame(struct swaybg_output *output, cairo_surface_t *surface) {
	uint32_t buffer_width, buffer_height;
	get_buffer_size(output, &buffer_width, &buffer_height);

	// Attach a new buffer if the desired size has changed
	struct wl_buffer *buf = NULL;
	if (buffer_width != output->buffer_width ||
			buffer_height != output->buffer_height) {
		buf = draw_buffer(output, surface,
			buffer_width, buffer_height);
		if (!buf) {
			return;
		}

		wl_surface_attach(output->surface, buf, 0, 0);
		wl_surface_damage_buffer(output->surface, 0, 0,
			buffer_width, buffer_height);

		output->buffer_width = buffer_width;
		output->buffer_height = buffer_height;
	}

	if (output->viewport) {
		wp_viewport_set_destination(output->viewport, output->width, output->height);
	} else {
		wl_surface_set_buffer_scale(output->surface, output->scale);
	}
	wl_surface_commit(output->surface);
	if (buf) {
		wl_buffer_destroy(buf);
	}
}

static double now(void) {
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec + ts.tv_nsec / 1e9;
}

// Whether the pictures are a stack of subsurfaces that is split here
static bool is_stack(const struct swaybg_output *output) {
	return output->config && output->config->n_images > 1 &&
		!output->state->niri_picks;
}

static struct desks *find_desks(struct swaybg_state *state, const char *output) {
	struct desks *d;
	wl_list_for_each(d, &state->desks, link) {
		if (output && strcmp(d->output, output) == 0) {
			return d;
		}
	}
	return NULL;
}

// Position between desktops at time `at`: niri's spring, from rest
static double desk_position(const struct swaybg_state *state,
		const struct desks *d, double at) {
	double t = fmax(at - d->start, 0), x0 = d->from - d->active;
	double w0 = sqrt(state->stiffness), beta = state->damping * w0;
	double env = exp(-beta * t), x;
	if (fabs(beta - w0) < 1e-6) {
		x = env * x0 * (1 + beta * t);
	} else if (beta < w0) {
		double w = sqrt(w0 * w0 - beta * beta);
		x = env * x0 * (cos(w * t) + beta / w * sin(w * t));
	} else {
		double w = sqrt(beta * beta - w0 * w0);
		// cosh and sinh written out: they overflow while env goes to zero
		x = x0 / 2 * ((1 + beta / w) * exp((w - beta) * t) +
			(1 - beta / w) * exp(-(w + beta) * t));
	}
	return fabs(x) < 0.0005 ? d->active : d->active + x;
}

static void frame_done(void *data, struct wl_callback *cb, uint32_t time) {
	struct swaybg_output *output = data;
	wl_callback_destroy(cb);
	output->frame = NULL;
}

static const struct wl_callback_listener frame_listener = {
	.done = frame_done,
};

static void crop_picture(struct swaybg_output *output, struct picture *pic) {
	// A crop outside the buffer, or an empty one, is a fatal protocol error
	double height = pic->buffer_height;
	if (height > 1) {
		height = height * pic->rows / output->height;
	}
	wp_viewport_set_source(pic->viewport, 0, 0,
		wl_fixed_from_int(pic->buffer_width), wl_fixed_from_double(height));
	wp_viewport_set_destination(pic->viewport, output->width, pic->rows);
}

static bool set_rows(struct swaybg_output *output, struct picture *pic, int rows) {
	if (pic->rows == rows) {
		return false;
	}
	pic->rows = rows;
	crop_picture(output, pic);
	wl_surface_commit(pic->surface);
	return true;
}

static bool raise_picture(struct swaybg_output *output, struct picture *pic) {
	if (output->topmost == pic->surface) {
		return false;
	}
	wl_subsurface_place_above(pic->subsurface, output->topmost);
	output->under = output->topmost;
	output->topmost = pic->surface;
	return true;
}

// Show what the output's desktops call for. Returns true while they are sliding.
static bool update_split(struct swaybg_output *output) {
	int n = is_stack(output) ? output->config->n_images : 0;
	if (!n || !output->topmost || !output->buffer_height) {
		return false;
	}
	for (int i = 0; i < n; i++) {
		if (!output->pics[i].buffer_height) {
			return false; // no buffer yet
		}
	}
	double t = now();
	if (output->frame && t - output->committed_at < 0.012) {
		return true; // the last split has not been drawn yet
	}

	struct desks *d = find_desks(output->state, output->name);
	int below = 0, above = 0, rows = 0;
	bool moving = false;
	if (d) {
		double x = desk_position(output->state, d, t + output->state->lead);
		moving = x != d->active;
		x = fmin(fmax(x, 0), d->n - 1);
		int k = (int)x;
		below = above = d->pics[k] % n;
		if (k + 1 < d->n) {
			above = d->pics[k + 1] % n;
			// middle of the gap between the two desktops
			double line = (x - k) * (1 + WORKSPACE_GAP) - WORKSPACE_GAP / 2;
			// steps of 4 fall on whole pixels at every quarter scale
			rows = (int)(line * output->height / 4) * 4;
			rows = rows < 0 ? 0 : rows;
			if (rows >= (int)output->height) {
				below = above;
			}
		}
	}

	bool changed = false;
	if (above == below || rows == 0) {
		changed |= set_rows(output, &output->pics[below], output->height);
		changed |= raise_picture(output, &output->pics[below]);
	} else {
		changed |= set_rows(output, &output->pics[below], output->height);
		if (output->topmost != output->pics[above].surface ||
				output->under != output->pics[below].surface) {
			changed |= raise_picture(output, &output->pics[below]);
			changed |= raise_picture(output, &output->pics[above]);
		}
		changed |= set_rows(output, &output->pics[above], rows);
	}
	if (changed) {
		if (moving && !output->frame) {
			output->frame = wl_surface_frame(output->surface);
			wl_callback_add_listener(output->frame, &frame_listener, output);
		}
		output->committed_at = t;
		wl_surface_commit(output->surface);
	}
	return moving;
}

// Attach the picture's pixels, or the background colour if it could not be
// loaded; it becomes visible with the parent's next commit
static void render_picture(struct swaybg_output *output, int i,
		cairo_surface_t *image) {
	struct picture *pic = &output->pics[i];
	uint32_t width = 1, height = 1;
	if (image) {
		get_buffer_size(output, &width, &height);
	}
	struct wl_buffer *buf = draw_buffer(output, image, width, height);
	if (!buf) {
		return;
	}
	pic->buffer_width = width;
	pic->buffer_height = height;
	pic->rows = output->height;
	wl_surface_attach(pic->surface, buf, 0, 0);
	wl_surface_damage_buffer(pic->surface, 0, 0, width, height);
	crop_picture(output, pic);
	wl_surface_commit(pic->surface);
	wl_buffer_destroy(buf);
}

// The parent of the pictures: one black pixel, stretched
static void render_parent(struct swaybg_output *output) {
	struct wl_buffer *buf = draw_buffer(output, NULL, 1, 1);
	if (!buf) {
		return;
	}
	wl_surface_attach(output->surface, buf, 0, 0);
	wl_surface_damage_buffer(output->surface, 0, 0, 1, 1);
	wp_viewport_set_destination(output->viewport, output->width, output->height);
	get_buffer_size(output, &output->buffer_width, &output->buffer_height);
	wl_surface_commit(output->surface);
	wl_buffer_destroy(buf);
	update_split(output);
}

static void create_pictures(struct swaybg_output *output) {
	struct swaybg_state *state = output->state;
	struct wl_region *none = wl_compositor_create_region(state->compositor);
	for (int i = 0; i < output->config->n_images; i++) {
		struct picture *pic = &output->pics[i];
		pic->surface = wl_compositor_create_surface(state->compositor);
		wl_surface_set_input_region(pic->surface, none);
		pic->subsurface = wl_subcompositor_get_subsurface(state->subcompositor,
			pic->surface, output->surface);
		pic->viewport = wp_viewporter_get_viewport(state->viewporter, pic->surface);
		output->topmost = pic->surface;
	}
	wl_region_destroy(none);
}

static void handle_command(struct swaybg_state *state, char *line) {
	char *save, *end, *name = strtok_r(line, " \r", &save);
	if (!name) {
		return;
	}
	long pic = strtol(name, &end, 10);
	char *word = strtok_r(NULL, " \r", &save);
	if (*end == '\0' && !word) { // a lone number: that picture, now, everywhere
		if (pic < 0 || pic > INT_MAX) {
			swaybg_log(LOG_ERROR, "Bad picture: %s", name);
			return;
		}
		struct swaybg_output *output;
		wl_list_for_each(output, &state->outputs, link) {
			struct desks *d = output->name ? find_desks(state, output->name) : NULL;
			if (!d && output->name) {
				d = calloc(1, sizeof(*d));
				d->output = strdup(output->name);
				wl_list_insert(&state->desks, &d->link);
			}
			if (d) {
				d->n = 1;
				d->active = 0;
				d->from = 0;
				d->ids[0] = -1;
				d->pics[0] = pic;
			}
		}
		return;
	}
	if (!word) {
		return;
	}

	long active_id = strtol(word, NULL, 10);
	struct desks next = { .active = -1 };
	while (next.n < MAX_DESKS && (word = strtok_r(NULL, " \r", &save))) {
		int p;
		if (sscanf(word, "%ld:%d", &next.ids[next.n], &p) != 2 || p < 0) {
			swaybg_log(LOG_ERROR, "Bad desktop: %s", word);
			return;
		}
		next.pics[next.n] = p;
		if (next.ids[next.n] == active_id) {
			next.active = next.n;
		}
		next.n++;
	}
	if (next.active < 0) {
		return;
	}

	struct desks *d = find_desks(state, name);
	double t = now();
	next.from = next.active;
	if (!d) {
		d = calloc(1, sizeof(*d));
		d->output = strdup(name);
		wl_list_insert(&state->desks, &d->link);
	} else {
		// niri does not slide to a desktop that has just arrived from another
		// output, and stops sliding when desktops are reordered
		bool known = false, reordered = false;
		for (int i = 0, last = -1; i < d->n; i++) {
			known |= d->ids[i] == active_id;
			for (int j = 0; j < next.n; j++) {
				if (next.ids[j] == d->ids[i]) {
					reordered |= j < last;
					last = j;
				}
			}
		}
		// Desktops added or removed above move the others without a slide
		for (int i = 0; known && !reordered && i < next.n; i++) {
			if (next.ids[i] != d->ids[d->active]) {
				continue;
			}
			int shift = i - d->active;
			if (i == next.active) {
				next.from = d->from + shift;
				next.start = d->start;
			} else {
				next.from = desk_position(state, d, t) + shift;
				next.start = t;
			}
			break;
		}
	}
	next.output = d->output;
	next.link = d->link;
	*d = next;
}

static void close_client(struct client *c) {
	close(c->fd);
	c->fd = -1;
	c->len = 0;
}

static void read_client(struct swaybg_state *state, struct client *c) {
	ssize_t got = read(c->fd, c->buf + c->len, sizeof(c->buf) - 1 - c->len);
	if (got < 0 && (errno == EAGAIN || errno == EINTR)) {
		return;
	}
	if (got <= 0) {
		close_client(c);
		return;
	}
	c->len += got;
	c->buf[c->len] = '\0';
	char *line = c->buf, *nl;
	while ((nl = strchr(line, '\n'))) {
		*nl = '\0';
		handle_command(state, line);
		line = nl + 1;
	}
	c->len -= line - c->buf;
	memmove(c->buf, line, c->len);
	if (c->len == sizeof(c->buf) - 1) {
		close_client(c); // no command is this long
	}
}

static int open_socket(void) {
	const char *dir = getenv("XDG_RUNTIME_DIR"), *path = getenv("SWAYBG_SOCKET");
	struct sockaddr_un addr = { .sun_family = AF_UNIX };
	int len = path ? snprintf(addr.sun_path, sizeof(addr.sun_path), "%s", path)
		: snprintf(addr.sun_path, sizeof(addr.sun_path),
			"%s/swaybg-desktops.sock", dir ? dir : "/tmp");
	if (len >= (int)sizeof(addr.sun_path)) {
		return -1;
	}
	int fd = socket(AF_UNIX, SOCK_STREAM, 0);
	if (fd < 0) {
		return -1;
	}
	fcntl(fd, F_SETFD, FD_CLOEXEC);
	fcntl(fd, F_SETFL, O_NONBLOCK);
	if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) == 0) {
		swaybg_log(LOG_ERROR, "Already running on %s", addr.sun_path);
		exit(EXIT_FAILURE);
	}
	unlink(addr.sun_path);
	if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0 || listen(fd, 4) < 0) {
		swaybg_log(LOG_ERROR, "Cannot listen on %s", addr.sun_path);
		close(fd);
		return -1;
	}
	return fd;
}

// Like wl_display_dispatch(), but also serves the socket and wakes after
// `timeout` ms (-1: never)
static bool dispatch(struct swaybg_state *state, int timeout) {
	while (wl_display_prepare_read(state->display) != 0) {
		if (wl_display_dispatch_pending(state->display) < 0) {
			return false;
		}
		timeout = 0; // something may have become dirty
	}
	// With the socket full, wait until the rest can be sent
	bool unsent = wl_display_flush(state->display) < 0 && errno == EAGAIN;

	struct pollfd fds[2 + MAX_CLIENTS] = {
		{ .fd = wl_display_get_fd(state->display),
			.events = POLLIN | (unsent ? POLLOUT : 0) },
		{ .fd = state->listen_fd, .events = POLLIN },
	};
	for (int i = 0; i < MAX_CLIENTS; i++) {
		fds[2 + i] = (struct pollfd){ .fd = state->clients[i].fd, .events = POLLIN };
	}
	int ready = poll(fds, 2 + MAX_CLIENTS, timeout);
	if (ready > 0 && (fds[0].revents & ~POLLOUT)) {
		if (wl_display_read_events(state->display) < 0) {
			return false;
		}
	} else {
		wl_display_cancel_read(state->display);
		if (ready < 0 && errno != EINTR) {
			return false;
		}
	}
	if (wl_display_dispatch_pending(state->display) < 0) {
		return false;
	}
	if (ready <= 0) {
		return true;
	}
	for (int i = 0; i < MAX_CLIENTS; i++) {
		if (fds[2 + i].revents) {
			read_client(state, &state->clients[i]);
		}
	}
	if (fds[1].revents) {
		int fd = accept(state->listen_fd, NULL, NULL);
		if (fd < 0 && (errno == EMFILE || errno == ENFILE)) {
			close(state->listen_fd); // it would stay readable and spin
			state->listen_fd = -1;
		}
		for (int i = 0; fd >= 0 && i < MAX_CLIENTS; i++) {
			if (state->clients[i].fd < 0) {
				fcntl(fd, F_SETFD, FD_CLOEXEC);
				fcntl(fd, F_SETFL, O_NONBLOCK);
				state->clients[i].fd = fd;
				fd = -1;
			}
		}
		if (fd >= 0) {
			close(fd);
		}
	}
	return true;
}

static void destroy_swaybg_image(struct swaybg_image *image) {
	if (!image) {
		return;
	}
	wl_list_remove(&image->link);
	free(image);
}

static void destroy_swaybg_output_config(struct swaybg_output_config *config) {
	if (!config) {
		return;
	}
	wl_list_remove(&config->link);
	free(config->output);
	free(config);
}

static void destroy_swaybg_output(struct swaybg_output *output) {
	if (!output) {
		return;
	}
	wl_list_remove(&output->link);
	if (output->frame) {
		wl_callback_destroy(output->frame);
	}
	for (int i = 0; i < MAX_PICS; i++) {
		if (output->pics[i].surface) {
			wp_viewport_destroy(output->pics[i].viewport);
			wl_subsurface_destroy(output->pics[i].subsurface);
			wl_surface_destroy(output->pics[i].surface);
		}
	}
	if (output->layer_surface != NULL) {
		zwlr_layer_surface_v1_destroy(output->layer_surface);
	}
	if (output->surface != NULL) {
		wl_surface_destroy(output->surface);
	}
	if (output->viewport != NULL) {
		wp_viewport_destroy(output->viewport);
	}
	if (output->fract_scale != NULL) {
		wp_fractional_scale_v1_destroy(output->fract_scale);
	}
	wl_output_destroy(output->wl_output);
	free(output->name);
	free(output->identifier);
	free(output);
}

static void layer_surface_configure(void *data,
		struct zwlr_layer_surface_v1 *surface,
		uint32_t serial, uint32_t width, uint32_t height) {
	struct swaybg_output *output = data;
	output->width = width;
	output->height = height;
	output->dirty = true;
	output->configure_serial = serial;
	output->needs_ack = true;
}

static void layer_surface_closed(void *data,
		struct zwlr_layer_surface_v1 *surface) {
	struct swaybg_output *output = data;
	swaybg_log(LOG_DEBUG, "Destroying output %s (%s)",
			output->name, output->identifier);
	destroy_swaybg_output(output);
}

static const struct zwlr_layer_surface_v1_listener layer_surface_listener = {
	.configure = layer_surface_configure,
	.closed = layer_surface_closed,
};

static void fract_preferred_scale(void *data, struct wp_fractional_scale_v1 *f,
		uint32_t scale) {
	struct swaybg_output *output = data;
	output->pref_fract_scale = scale;
}

static const struct wp_fractional_scale_v1_listener fract_scale_listener = {
	.preferred_scale = fract_preferred_scale
};

static void output_geometry(void *data, struct wl_output *output, int32_t x,
		int32_t y, int32_t width_mm, int32_t height_mm, int32_t subpixel,
		const char *make, const char *model, int32_t transform) {
	// Who cares
}

static void output_mode(void *data, struct wl_output *output, uint32_t flags,
		int32_t width, int32_t height, int32_t refresh) {
	// Who cares
}

static void create_layer_surface(struct swaybg_output *output) {
	output->surface = wl_compositor_create_surface(output->state->compositor);
	assert(output->surface);

	// Empty input region
	struct wl_region *input_region =
		wl_compositor_create_region(output->state->compositor);
	assert(input_region);
	wl_surface_set_input_region(output->surface, input_region);
	wl_region_destroy(input_region);

	if (output->state->fract_scale_manager) {
		output->fract_scale = wp_fractional_scale_manager_v1_get_fractional_scale(
			output->state->fract_scale_manager, output->surface);
		assert(output->fract_scale);
		wp_fractional_scale_v1_add_listener(output->fract_scale,
			&fract_scale_listener, output);
	}

	if (output->state->viewporter &&
			(output->config->mode == BACKGROUND_MODE_SOLID_COLOR ||
				is_stack(output) ||
				output->state->fract_scale_manager)) {
		output->viewport =  wp_viewporter_get_viewport(
			output->state->viewporter, output->surface);
	}

	char namespace[32] = "wallpaper";
	if (is_stack(output)) {
		create_pictures(output);
	} else if (output->config->n_images > 1) {
		snprintf(namespace, sizeof(namespace), "wallpaper-%d-of-%d",
			output->picture, output->config->n_images);
	}

	output->layer_surface = zwlr_layer_shell_v1_get_layer_surface(
			output->state->layer_shell, output->surface, output->wl_output,
			ZWLR_LAYER_SHELL_V1_LAYER_BACKGROUND, namespace);
	assert(output->layer_surface);

	zwlr_layer_surface_v1_set_size(output->layer_surface, 0, 0);
	zwlr_layer_surface_v1_set_anchor(output->layer_surface,
			ZWLR_LAYER_SURFACE_V1_ANCHOR_TOP |
			ZWLR_LAYER_SURFACE_V1_ANCHOR_RIGHT |
			ZWLR_LAYER_SURFACE_V1_ANCHOR_BOTTOM |
			ZWLR_LAYER_SURFACE_V1_ANCHOR_LEFT);
	zwlr_layer_surface_v1_set_exclusive_zone(output->layer_surface, -1);
	zwlr_layer_surface_v1_add_listener(output->layer_surface,
			&layer_surface_listener, output);
	wl_surface_commit(output->surface);
}

// Ask niri for its workspaces: only a patched one says which wallpaper each has
static bool ask_niri(void) {
	const char *path = getenv("NIRI_SOCKET");
	struct sockaddr_un addr = { .sun_family = AF_UNIX };
	if (!path || strlen(path) >= sizeof(addr.sun_path)) {
		return false;
	}
	strcpy(addr.sun_path, path);
	int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
	if (fd < 0) {
		return false;
	}
	struct timeval timeout = { .tv_sec = 10 };
	setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
	static const char request[] = "\"Workspaces\"\n";
	char reply[16384];
	size_t len = 0;
	if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) == 0 &&
			send(fd, request, sizeof(request) - 1, MSG_NOSIGNAL) > 0) {
		ssize_t got;
		while (len < sizeof(reply) - 1 &&
				(got = read(fd, reply + len, sizeof(reply) - 1 - len)) > 0) {
			len += got;
			if (reply[len - 1] == '\n') {
				break;
			}
		}
	}
	close(fd);
	reply[len] = '\0';
	// Quotes inside a workspace name are escaped, so this cannot be one
	return strstr(reply, ",\"wallpaper\":") != NULL;
}

static void add_output(struct swaybg_state *state, uint32_t name, int picture);

static void output_done(void *data, struct wl_output *wl_output) {
	struct swaybg_output *output = data;
	if (!output->config) {
		swaybg_log(LOG_DEBUG, "Could not find config for output %s (%s)",
				output->name, output->identifier);
		destroy_swaybg_output(output);
	} else if (!output->layer_surface) {
		swaybg_log(LOG_DEBUG, "Found config %s for output %s (%s)",
				output->config->output, output->name, output->identifier);
		struct swaybg_state *state = output->state;
		if (output->config->n_images > 1 && !state->niri_asked) {
			state->niri_asked = true; // there is an output, so also a workspace
			state->niri_picks = ask_niri();
			swaybg_log(LOG_INFO, "%s puts the pictures on the desktops",
				state->niri_picks ? "niri" : "swaybg-desktops");
		}
		for (int i = 1; state->niri_picks && output->picture == 0 &&
				i < output->config->n_images; i++) {
			add_output(state, output->wl_name, i);
		}
		create_layer_surface(output);
	}
}

static void output_scale(void *data, struct wl_output *wl_output,
		int32_t scale) {
	struct swaybg_output *output = data;
	output->scale = scale;
	if (output->state->run_display && output->width > 0 && output->height > 0) {
		output->dirty = true;
	}
}

static void find_config(struct swaybg_output *output, const char *name) {
	struct swaybg_output_config *config = NULL;
	wl_list_for_each(config, &output->state->configs, link) {
		if (strcmp(config->output, name) == 0) {
			output->config = config;
			return;
		} else if (!output->config && strcmp(config->output, "*") == 0) {
			output->config = config;
		}
	}
}

static void output_name(void *data, struct wl_output *wl_output,
		const char *name) {
	struct swaybg_output *output = data;
	output->name = strdup(name);

	// If description was sent first, the config may already be populated. If
	// there is an identifier config set, keep it.
	if (!output->config || strcmp(output->config->output, "*") == 0) {
		find_config(output, name);
	}
}

static void output_description(void *data, struct wl_output *wl_output,
		const char *description) {
	struct swaybg_output *output = data;

	// wlroots currently sets the description to `make model serial (name)`
	// If this changes in the future, this will need to be modified.
	char *paren = strrchr(description, '(');
	if (paren) {
		size_t length = paren - description;
		output->identifier = malloc(length);
		if (!output->identifier) {
			swaybg_log(LOG_ERROR, "Failed to allocate output identifier");
			return;
		}
		strncpy(output->identifier, description, length);
		output->identifier[length - 1] = '\0';

		find_config(output, output->identifier);
	}
}

static const struct wl_output_listener output_listener = {
	.geometry = output_geometry,
	.mode = output_mode,
	.done = output_done,
	.scale = output_scale,
	.name = output_name,
	.description = output_description,
};

static void add_output(struct swaybg_state *state, uint32_t name, int picture) {
	struct swaybg_output *output = calloc(1, sizeof(struct swaybg_output));
	output->state = state;
	output->scale = 1;
	output->wl_name = name;
	output->picture = picture;
	output->wl_output =
		wl_registry_bind(state->registry, name, &wl_output_interface, 4);
	wl_output_add_listener(output->wl_output, &output_listener, output);
	wl_list_insert(&state->outputs, &output->link);
}

static void handle_global(void *data, struct wl_registry *registry,
		uint32_t name, const char *interface, uint32_t version) {
	struct swaybg_state *state = data;
	if (strcmp(interface, wl_compositor_interface.name) == 0) {
		state->compositor =
			wl_registry_bind(registry, name, &wl_compositor_interface, 4);
	} else if (strcmp(interface, wl_subcompositor_interface.name) == 0) {
		state->subcompositor =
			wl_registry_bind(registry, name, &wl_subcompositor_interface, 1);
	} else if (strcmp(interface, wl_shm_interface.name) == 0) {
		state->shm = wl_registry_bind(registry, name, &wl_shm_interface, 1);
	} else if (strcmp(interface, wl_output_interface.name) == 0) {
		add_output(state, name, 0);
	} else if (strcmp(interface, zwlr_layer_shell_v1_interface.name) == 0) {
		state->layer_shell =
			wl_registry_bind(registry, name, &zwlr_layer_shell_v1_interface, 1);
	} else if (strcmp(interface, wp_viewporter_interface.name) == 0) {
		state->viewporter = wl_registry_bind(registry, name,
			&wp_viewporter_interface, 1);
	} else if (strcmp(interface,
			wp_single_pixel_buffer_manager_v1_interface.name) == 0) {
		state->single_pixel_buffer_manager = wl_registry_bind(registry, name,
			&wp_single_pixel_buffer_manager_v1_interface, 1);
	} else if (strcmp(interface, wp_fractional_scale_manager_v1_interface.name) == 0) {
		state->fract_scale_manager = wl_registry_bind(registry, name,
			&wp_fractional_scale_manager_v1_interface, 1);
	}
}

static void handle_global_remove(void *data, struct wl_registry *registry,
		uint32_t name) {
	struct swaybg_state *state = data;
	struct swaybg_output *output, *tmp;
	wl_list_for_each_safe(output, tmp, &state->outputs, link) {
		if (output->wl_name == name) {
			swaybg_log(LOG_DEBUG, "Destroying output %s (%s)",
					output->name, output->identifier);
			destroy_swaybg_output(output); // there may be one per picture
		}
	}
}

static const struct wl_registry_listener registry_listener = {
	.global = handle_global,
	.global_remove = handle_global_remove,
};

static bool store_swaybg_output_config(struct swaybg_state *state,
		struct swaybg_output_config *config) {
	struct swaybg_output_config *oc = NULL;
	wl_list_for_each(oc, &state->configs, link) {
		if (strcmp(config->output, oc->output) == 0) {
			// Merge on top
			if (config->image_path) {
				oc->image_path = config->image_path;
				memcpy(oc->paths, config->paths, sizeof(oc->paths));
				oc->n_images = config->n_images;
			}
			if (config->color) {
				oc->color = config->color;
			}
			if (config->mode != BACKGROUND_MODE_INVALID) {
				oc->mode = config->mode;
			}
			return false;
		}
	}
	// New config, just add it
	wl_list_insert(&state->configs, &config->link);
	return true;
}

static void parse_command_line(int argc, char **argv,
		struct swaybg_state *state) {
	static struct option long_options[] = {
		{"color", required_argument, NULL, 'c'},
		{"help", no_argument, NULL, 'h'},
		{"image", required_argument, NULL, 'i'},
		{"lead", required_argument, NULL, 'l'},
		{"mode", required_argument, NULL, 'm'},
		{"output", required_argument, NULL, 'o'},
		{"spring", required_argument, NULL, 's'},
		{"version", no_argument, NULL, 'v'},
		{0, 0, 0, 0}
	};

	const char *usage =
		"Usage: swaybg <options...>\n"
		"\n"
		"  -c, --color RRGGBB     Set the background color.\n"
		"  -h, --help             Show help message and quit.\n"
		"  -i, --image <path>     Set the image to display. Repeat it to give\n"
		"                         desktops different images (see main.c).\n"
		"  -l, --lead <ms>        How far to run ahead of the clock when sliding.\n"
		"  -m, --mode <mode>      Set the mode to use for the image.\n"
		"  -o, --output <name>    Set the output to operate on or * for all.\n"
		"  -s, --spring <damping-ratio>,<stiffness>\n"
		"                         niri's workspace-switch spring.\n"
		"  -v, --version          Show the version number and quit.\n"
		"\n"
		"Background Modes:\n"
		"  stretch, fit, fill, center, tile, or solid_color\n";

	struct swaybg_output_config *config = calloc(1, sizeof(struct swaybg_output_config));
	config->output = strdup("*");
	config->mode = BACKGROUND_MODE_INVALID;
	wl_list_init(&config->link); // init for safe removal

	int c;
	while (1) {
		int option_index = 0;
		c = getopt_long(argc, argv, "c:hi:l:m:o:s:v", long_options, &option_index);
		if (c == -1) {
			break;
		}
		switch (c) {
		case 'c':  // color
			if (!parse_color(optarg, &config->color)) {
				swaybg_log(LOG_ERROR, "%s is not a valid color for swaybg. "
					"Color should be specified as rrggbb or #rrggbb (no alpha).", optarg);
				continue;
			}
			break;
		case 'i':  // image
			if (config->n_images == MAX_PICS) {
				swaybg_log(LOG_ERROR, "At most %d images", MAX_PICS);
				break;
			}
			config->paths[config->n_images++] = optarg;
			config->image_path = config->paths[0];
			break;
		case 'l':  // lead
			state->lead = atof(optarg) / 1000;
			break;
		case 's':  // spring
			if (sscanf(optarg, "%lf,%lf", &state->damping, &state->stiffness) != 2 ||
					!(state->damping > 0 && state->damping < 100) ||
					!(state->stiffness > 0 && state->stiffness < 1e9)) {
				swaybg_log(LOG_ERROR, "Invalid spring: %s", optarg);
				exit(EXIT_FAILURE);
			}
			break;
		case 'm':  // mode
			config->mode = parse_background_mode(optarg);
			if (config->mode == BACKGROUND_MODE_INVALID) {
				swaybg_log(LOG_ERROR, "Invalid mode: %s", optarg);
			}
			break;
		case 'o':  // output
			if (config && !store_swaybg_output_config(state, config)) {
				// Empty config or merged on top of an existing one
				destroy_swaybg_output_config(config);
			}
			config = calloc(1, sizeof(struct swaybg_output_config));
			config->output = strdup(optarg);
			config->mode = BACKGROUND_MODE_INVALID;
			wl_list_init(&config->link);  // init for safe removal
			break;
		case 'v':  // version
			fprintf(stdout, "swaybg version " SWAYBG_VERSION "\n");
			exit(EXIT_SUCCESS);
			break;
		default:
			fprintf(c == 'h' ? stdout : stderr, "%s", usage);
			exit(c == 'h' ? EXIT_SUCCESS : EXIT_FAILURE);
		}
	}
	if (config && !store_swaybg_output_config(state, config)) {
		// Empty config or merged on top of an existing one
		destroy_swaybg_output_config(config);
	}

	// Check for invalid options
	if (optind < argc) {
		config = NULL;
		struct swaybg_output_config *tmp = NULL;
		wl_list_for_each_safe(config, tmp, &state->configs, link) {
			destroy_swaybg_output_config(config);
		}
		// continue into empty list
	}
	if (wl_list_empty(&state->configs)) {
		fprintf(stderr, "%s", usage);
		exit(EXIT_FAILURE);
	}

	// Set default mode and remove empties
	config = NULL;
	struct swaybg_output_config *tmp = NULL;
	wl_list_for_each_safe(config, tmp, &state->configs, link) {
		if (!config->image_path && !config->color) {
			destroy_swaybg_output_config(config);
		} else if (config->mode == BACKGROUND_MODE_INVALID) {
			config->mode = config->image_path
				? BACKGROUND_MODE_STRETCH
				: BACKGROUND_MODE_SOLID_COLOR;
		}
	}
}

int main(int argc, char **argv) {
	swaybg_log_init(LOG_DEBUG);

	struct swaybg_state state = {
		.listen_fd = -1, .damping = 1, .stiffness = 1000, // niri's defaults
	};
	wl_list_init(&state.desks);
	for (int i = 0; i < MAX_CLIENTS; i++) {
		state.clients[i].fd = -1;
	}
	wl_list_init(&state.configs);
	wl_list_init(&state.outputs);
	wl_list_init(&state.images);

	parse_command_line(argc, argv, &state);

	// Identify distinct image paths which will need to be loaded
	struct swaybg_image *image;
	struct swaybg_output_config *config;
	bool several = false;
	wl_list_for_each(config, &state.configs, link) {
		several |= config->n_images > 1;
		for (int i = 0; i < config->n_images; i++) {
			wl_list_for_each(image, &state.images, link) {
				if (strcmp(image->path, config->paths[i]) == 0) {
					config->images[i] = image;
					break;
				}
			}
			if (!config->images[i]) {
				image = calloc(1, sizeof(struct swaybg_image));
				image->path = config->paths[i];
				wl_list_insert(&state.images, &image->link);
				config->images[i] = image;
			}
		}
		config->image = config->images[0];
	}

	state.display = wl_display_connect(NULL);
	if (!state.display) {
		swaybg_log(LOG_ERROR, "Unable to connect to the compositor. "
				"If your compositor is running, check or set the "
				"WAYLAND_DISPLAY environment variable.");
		return 1;
	}

	struct wl_registry *registry = wl_display_get_registry(state.display);
	state.registry = registry;
	wl_registry_add_listener(registry, &registry_listener, &state);
	if (wl_display_roundtrip(state.display) < 0) {
		swaybg_log(LOG_ERROR, "wl_display_roundtrip failed");
		return 1;
	}
	if (state.compositor == NULL || state.shm == NULL ||
			state.layer_shell == NULL || (several &&
			(state.subcompositor == NULL || state.viewporter == NULL))) {
		swaybg_log(LOG_ERROR, "Missing a required Wayland interface");
		return 1;
	}

	// Also with one picture: the shell notices by its connection if this dies
	state.listen_fd = open_socket();

	state.run_display = true;
	int timeout = -1;
	while (dispatch(&state, timeout) && state.run_display) {
		// Send acks, and determine which images need to be loaded
		struct swaybg_output *output;
		wl_list_for_each(output, &state.outputs, link) {
			if (output->needs_ack) {
				output->needs_ack = false;
				zwlr_layer_surface_v1_ack_configure(
						output->layer_surface,
						output->configure_serial);
			}

			if (output->dirty) {
				uint32_t buffer_width, buffer_height;
				get_buffer_size(output, &buffer_width, &buffer_height);
				bool buffer_change = output->buffer_width != buffer_width ||
					output->buffer_height != buffer_height;
				if (output->config->image && buffer_change) {
					for (int i = 0; i < output->config->n_images; i++) {
						if (is_stack(output) || i == output->picture) {
							output->config->images[i]->load_required = true;
						}
					}
				}
			}
		}

		// Load images, render associated frames, and unload
		wl_list_for_each(image, &state.images, link) {
			if (!image->load_required) {
				continue;
			}

			image->load_required = false;
			cairo_surface_t *surface = load_background_image(image->path);
			if (!surface) {
				swaybg_log(LOG_ERROR, "Failed to load image: %s", image->path);
			}

			wl_list_for_each(output, &state.outputs, link) {
				if (output->dirty && is_stack(output)) {
					for (int i = 0; i < output->config->n_images; i++) {
						if (output->config->images[i] == image) {
							render_picture(output, i, surface);
						}
					}
				} else if (surface && output->dirty &&
						output->config->images[output->picture] == image) {
					output->dirty = false;
					render_frame(output, surface);
				}
			}

			if (surface) {
				cairo_surface_destroy(surface);
			}
			malloc_trim(0); // glibc would keep the decoded picture's memory
		}

		// Redraw outputs without associated image
		wl_list_for_each(output, &state.outputs, link) {
			if (output->dirty) {
				output->dirty = false;
				if (is_stack(output)) {
					render_parent(output);
				} else {
					render_frame(output, NULL);
				}
			}
		}

		timeout = -1;
		wl_list_for_each(output, &state.outputs, link) {
			if (update_split(output)) {
				timeout = 4;
			}
		}
	}

	struct swaybg_output *output, *tmp_output;
	wl_list_for_each_safe(output, tmp_output, &state.outputs, link) {
		destroy_swaybg_output(output);
	}

	struct swaybg_output_config *tmp_config = NULL;
	wl_list_for_each_safe(config, tmp_config, &state.configs, link) {
		destroy_swaybg_output_config(config);
	}

	struct swaybg_image *tmp_image;
	wl_list_for_each_safe(image, tmp_image, &state.images, link) {
		destroy_swaybg_image(image);
	}

	return 0;
}
