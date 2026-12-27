<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Visual source verification / Verificación de fuentes
This is a reviewed source selection, not installation software. Use an isolated Linux x86_64 environment; do not run privileged package scripts or replace system files. SHA256SUMS verifies the selection as provided; manifests identify corresponding versions and omissions.

## Plasmoids and translation
Existing applets are Qt/QML/JS, Plasma 6.8.4 and Qt 6.12.1. Review metadata and editable files. Their compiled resources and dependencies are separate; the selected tree does not supply the full native plugin set, all graphics, or production panel configuration. Four Spanish gettext source catalogs in translations/ are matched to Beta 1:
- Hub: MO SHA 7c318f4af3c8855303ff4db1034d2bbd8640f80af84456e377b945f0130974fd
- Island: MO SHA 9e6246f3803ab666257a4c2426450c8d243f24015a8067a9d23cc519fdd7091c
- Orbe: MO SHA 625b1a772de399f9be75dd7916ac618aab6dc8c82a70dbb78f73517fbc0cf742
- Quick: MO SHA 8affe72488e8b5fe384eaee19f80093eaadc3bd111c7a0434cbd35cc91601612
Use msgfmt input.po -o output.mo in an isolated work directory. No compiled MO included.

## Aurora
Historical original GLSL SHA b2b1e7b59195b8d2d5b2e3f681bde20ad0620728dd2ac68167b25ca1de8972db. Five installed QSB copies (Island, Orbe, Pager, Quick and visual engine) have identical SHA b81199caec9375f149cac0e4452cdc7f9b55e2d9065ef8890dfaa470e827b738. Historical recipe:
    qsb --glsl '100 es,120,150' --hlsl 50 --msl 12 -o aurora.frag.qsb aurora-shader/aurora.frag
The previous Qt 6.12.1 qsb trial produced a different binary container SHA a788f6d2a37c93d73529446f12a33bafe0c28bc565a78f2b487110139dbc5afc. Do not claim exact QSB reproduction; no generated QSB included.

## Audio Visualizer and WindowTitle
Source files are QML/JS and configurations. Audio uses CAVA as a separate dependency; do not install a second unmanaged copy on top of the system package. The entire 43-file audio payload was recovered from Beta1 and its historical correspondence checked. Its older documentation is preserved for attribution, not a current installation instruction. WindowTitle likewise retains its metadata, source and GPLv2 license. No new live Plasma/CAVA validation in this round.

## Visual engine plugin
Historical R7 source anchor 6ce0eb6ff6b9a1daf8f68a64478dfcbd5ad8a89a; upstream Plasma Panel Colorizer v7.3.0. The distributed Beta1 -8 plugin SHA d8b31a0c7a989258df596324b172a286b658a628e431a05ec949799fc218a3d3 equals the prior R7 evidence. Native source files are byte-identical to R7 source archive. Historic build command, with Qt 6.12.0 and CMake/ECM Plasma development headers:
    cmake -S third_party/panel-colorizer/native -B build -DBUILD_PLUGIN=ON -DCMAKE_BUILD_TYPE=Release -DCMAKE_CXX_FLAGS="-march=x86-64 -mtune=generic"
    cmake --build build --parallel 1
No install. The source selection lacks preview/icon assets and complete package recipe of Beta1 -8; the command documents the historical native plugin build only. The exact build has not been rerun from this partial selection.

## Panels and Island/SNI
Historical panel QML is included to support review, not claimed as current package 0.1.0-6 complete source. Historic CMake/build recipes without resolved coverage are held. SNI partial explicitly licensed source similarly cannot relink the complete shipped module; original CMake/XML and bridge, five objects, and terms are unresolved. Prior R3 Plasma Windowed mock proof remains: activation, context menu click, heartbeat. It was not a full Plasma desktop/hardware test and is not repeated here.

Documentación propia CC-BY-4.0, attribution AurviOS project, 2026; https://creativecommons.org/licenses/by/4.0/.
