#!/usr/bin/bash
set -euo pipefail
[[ "$#" == 1 && "$1" == AUTORIZADO-COMPILACION-REBASE-34 ]]
export SOURCE_DATE_EPOCH=1798603200 LC_ALL=C LANG=C
incs=(-I/usr/include/qt6 -I/usr/include/qt6/QtCore -I/usr/include/qt6/QtQml -I/usr/include/qt6/QtDBus -I/usr/include/qt6/QtGui -I/usr/include/qt6/QtQuick -I/usr/include/qt6/QtNetwork -I/usr/include/KF6/KWindowSystem)
[[ -f editor.cpp && -f bridge.cpp && -f common.h && ! -e built ]]
mkdir built
for x in bridge editor; do /usr/lib/qt6/moc "${incs[@]}" "$x.cpp" -o "$x.moc"; done
g++ -std=c++17 -O1 -fPIC "${incs[@]}" -shared bridge.cpp -o built/libaurvistudiobridge.so -lQt6Qml -lQt6DBus -lQt6Core -lQt6Gui -lKF6WindowSystem
g++ -std=c++17 -O1 -fPIC "${incs[@]}" editor.cpp -o built/aurvi-studio -lQt6Quick -lQt6Qml -lQt6DBus -lQt6Gui -lQt6Core
/usr/lib/qt6/bin/lrelease aurvi-studio_en.ts -qm built/aurvi-studio_en.qm
(cd built; sha256sum * > SHA256SUMS)
