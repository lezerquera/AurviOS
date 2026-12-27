#!/usr/bin/env bash
# Ejemplo auditable: no se ha ejecutado en la preparación privada.
set -euo pipefail
umask 077
[ "$#" -eq 2 ] || { echo 'uso: bash reenlazar-con-objetos.sh LIBDBUSMENUQT.a DIRECTORIO-NUEVO' >&2; exit 64; }
bundle=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
archive=$(realpath -e -- "$1")
test -f "$archive"
target=$(realpath -m -- "$2")
case "$target" in "$bundle"|"$bundle"/*) echo 'El destino no debe estar dentro del material original.' >&2; exit 64;; esac
test ! -e "$target" && test ! -L "$target"
test -n "${QT_LIBDIR:-}" || { echo 'Define QT_LIBDIR con la ruta de bibliotecas Qt 6.12.1.' >&2; exit 64; }
q=$(realpath -e -- "$QT_LIBDIR")
gl=$(realpath -e -- "${OPENGL_LIBDIR:-"$q"}")
for i in Quick OpenGL Qml Network Widgets Gui DBus Core; do
    test -f "$q/libQt6$i.so.6.12.1"
done
test -f "$gl/libGLX.so" && test -f "$gl/libOpenGL.so"
cc=${CXX:-c++}
command -v "$cc" >/dev/null
(cd -- "$bundle" && sha256sum --quiet -c SHA256SUMS)
mkdir -- "$target"
a="$bundle/objetos/islandsni"
b="$bundle/objetos/islandsniplugin"
"$cc" -fPIC -O3 -DNDEBUG -shared -Wl,-soname,libislandsni.so \
    -Xlinker -rpath -Xlinker '$ORIGIN' -o "$target/libislandsni.so" \
    "$a/mocs_compilation.cpp.o" "$a/islandsni_qmltyperegistrations.cpp.o" \
    "$a/qrc_qmake_org_capsule_island_sni.cpp.o" \
    "$q/libQt6Quick.so.6.12.1" "$archive" "$q/libQt6OpenGL.so.6.12.1" \
    "$q/libQt6Qml.so.6.12.1" "$q/libQt6Network.so.6.12.1" \
    "$q/libQt6Widgets.so.6.12.1" "$q/libQt6Gui.so.6.12.1" \
    "$q/libQt6DBus.so.6.12.1" "$q/libQt6Core.so.6.12.1" \
    "$gl/libGLX.so" "$gl/libOpenGL.so"
"$cc" -fPIC -O3 -DNDEBUG -shared \
    -Xlinker -rpath -Xlinker '$ORIGIN' -o "$target/libislandsniplugin.so" \
    "$b/mocs_compilation.cpp.o" "$b/islandsniplugin_org_capsule_island_sniPlugin.cpp.o" \
    -L"$target" -l:libislandsni.so "$q/libQt6Qml.so.6.12.1" \
    "$q/libQt6Network.so.6.12.1" "$q/libQt6Core.so.6.12.1"
sha256sum -- "$target/libislandsni.so" "$target/libislandsniplugin.so"
