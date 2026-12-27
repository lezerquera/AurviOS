#!/bin/sh
# Builds only the three isolated ELF helpers and translation catalogue, never executes them.
set -eu
export LC_ALL=C
umask 022
test "$(id -u)" -ne 0
src="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)"
out="${1:?existing empty output directory}"
test -d "$out"
test -z "$(ls -A -- "$out")"
out="$(CDPATH= cd -- "$out" && pwd -P)"
test "$out" != "$src"
# Audio binaries: exact reference commands recorded previously.
gcc -O2 -Wall -Wextra "$src/native-sources/audio/audio_mute_native.c" -o "$out/audio_mute_native" -lpulse
g++ -O2 -std=c++17 -fPIC -I/usr/include/qt6 -I/usr/include/qt6/QtCore -I/usr/include/qt6/QtGui -I/usr/include/qt6/QtWidgets "$src/native-sources/audio/audio_consent.cpp" -o "$out/audio_consent" -lQt6Widgets -lQt6Gui -lQt6Core
# idle-watch: original generated sources; validate the regeneration separately.
iw="$src/native-sources/idle-watch"
tmp="$(mktemp -d "$out/.idle-build.XXXXXX")"
trap 'rm -rf -- "$tmp"' EXIT HUP INT TERM
wayland-scanner client-header "$iw/upstream/ext-idle-notify-v1.xml" "$tmp/idle-protocol.h"
wayland-scanner private-code "$iw/upstream/ext-idle-notify-v1.xml" "$tmp/idle-protocol.c"
cmp "$tmp/idle-protocol.h" "$iw/upstream/idle-protocol.h"
cmp "$tmp/idle-protocol.c" "$iw/upstream/idle-protocol.c"
cp "$iw/idle_watch.c" "$tmp/"
(cd "$tmp"; cc -march=x86-64 -mtune=generic -O2 -DNDEBUG -Wall -Wextra -Werror -fstack-protector-strong -fPIE -pie -Wl,-z,relro,-z,now idle_watch.c idle-protocol.c -o idle-watch -lwayland-client)
strip --strip-all -o "$out/idle-watch" "$tmp/idle-watch"
msgfmt --check-format -o "$out/aurvios-mind-backend.mo" "$src/translations/aurvios-mind-backend_en.po"
(cd "$out"; sha256sum -c <<'HASH'
1f68bbc0cf042c116ec5549ec05032196f2eed29b2878a44d8bb151fca29c4cc  audio_mute_native
fec3957f514ab42bc1a17e78f1738cbe4c9a56a78c748da2adca8373b9299829  audio_consent
269214ae25503ae7685613c42cd15db6519848d633c4987fc0ae24dfed82fc2e  idle-watch
f17c3ebc6af612266608a00be319e4a3b17671860356d79b0e45f331a6026c55  aurvios-mind-backend.mo
HASH
)
