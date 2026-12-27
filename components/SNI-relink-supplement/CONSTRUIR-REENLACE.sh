#!/bin/bash
set -euo pipefail
lote=$(cd "$(dirname "$0")" && pwd -P)
dest=$1
test ! -e "$dest"
mkdir -p "$dest"
cmake -S "$lote/fuente/island-sni/native" -B "$dest/build" -G Ninja -DCMAKE_MAKE_PROGRAM="${NINJA:-ninja}" -DECM_DIR="${ECM_DIR:-/usr/share/ECM/cmake}" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_CXX_FLAGS="${CXXFLAGS:-}"
cmake --build "$dest/build" --target dbusmenuqt --parallel 1
QT_LIBDIR="${QT_LIBDIR:-/usr/lib}" bash "$lote/receta/reenlazar-con-objetos.sh" "$dest/build/dbusmenu/libdbusmenuqt.a" "$dest/relink"
