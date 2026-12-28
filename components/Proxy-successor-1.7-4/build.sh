#!/usr/bin/bash
set -euo pipefail; umask 077
S=$(cd -- "$(dirname -- "$0")" && pwd -P); O=${1:?new output dir}; mkdir -m700 "$O"; O=$(cd "$O" && pwd -P)
cp "$S/capsuleproxy.cpp" "$S/style.json" "$O/"; cd "$O"
T=/usr/include/qt6
/usr/lib/qt6/moc -I"$T" -I"$T/QtCore" -I"$T/QtGui" -I"$T/QtWidgets" capsuleproxy.cpp -o capsuleproxy.moc
/usr/bin/g++ -std=c++17 -O2 -fPIC -shared -Wall -Wextra -Werror -ffile-prefix-map="$O"=. -I"$T" -I"$T/QtCore" -I"$T/QtGui" -I"$T/QtWidgets" capsuleproxy.cpp -Wl,-soname,libcapsuleproxy.so -Wl,--build-id=sha1 -lQt6Widgets -lQt6Gui -lQt6Core -o libcapsuleproxy.so
sha256sum libcapsuleproxy.so
