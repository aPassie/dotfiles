#!/bin/sh
# Compiles every shader here into the .qsb file the QML loads: ./build.sh
# glass.glsl is shared code that the others #include, so it is not compiled on its own.
cd "$(dirname "$0")" || exit 1
for f in *.frag; do
    /usr/lib/qt6/bin/qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o "${f}.qsb" "$f" || exit 1
done
