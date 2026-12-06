# Ethernet loses its routes about 5 minutes after plugging in while Wi-Fi is also connected

Applies to: Linux with NetworkManager, wired and Wi-Fi interfaces on the same IPv4 subnet.

## What you see

- You plug in a cable. The wired connection comes up and keeps its address.
- About 5 minutes later NetworkManager drops the wired connection's IPv4 routes, and traffic silently carries on over Wi-Fi.
- `nmcli` still shows the wired connection as connected, so it looks fine, but it is not carrying traffic.
- The NetworkManager log reports an address conflict for the wired connection's IP, with a host whose MAC address turns out to be your own Wi-Fi card's.

## Why

By default Linux answers ARP requests for any local IP address on any interface (ARP flux). With both interfaces on the same subnet, the Wi-Fi NIC answers ARP for the wired interface's address. NetworkManager's duplicate address detection then sees "another host" claiming the address, and the wired side loses its routes.

## Fix

Make each interface answer ARP only for its own addresses, and announce itself with the right source address:

```
# /etc/sysctl.d/90-multihome-arp.conf
net.ipv4.conf.all.arp_ignore=1
net.ipv4.conf.all.arp_announce=2
```

Apply without rebooting:

```sh
sudo sysctl --system
```

Reconnect the wired connection afterwards.

While debugging I had temporarily set `ipv4.dad-timeout` to 0 on the wired profile and then put it back to the default (-1). That only hides the symptom, so leave it at the default once the sysctl is in.

## How to check

Do not trust "connected" in `nmcli`. Check where traffic actually goes:

```sh
ip route show default
journalctl -u NetworkManager | grep -i conflict
```

If the default route is on Wi-Fi while the cable is plugged in, or the log mentions an address conflict, this is the cause.

## In this repo

The sysctl file is a system file I added by hand and is not in this repo; the two lines above are its whole content.
