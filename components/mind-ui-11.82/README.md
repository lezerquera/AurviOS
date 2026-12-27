# Aurvi Mind — source and notice selection / selección de fuentes y avisos

This directory documents a subset of the distributed Beta 1 applet (Plasmoides 11.82), SHA-256 d5614df30daa1731a61051c43ee0b24da7501690887679250b35cd819cd620f7. Historical KPlugin metadata identifies Leza and GPL-3.0+. 53 original members are byte-for-byte identical. This is source inspection material, not a complete corresponding-source release or installable applet. The original historic README and installer describe a previous version and are retained for source traceability; NEVER execute instalar.sh from this selection.

The retained HudRing.qml explicitly adapts the free-orbit code of CapsuleLauncherMotion.qml (historical SHA-256 13ca532cce295d160ee3ff23b5d8c31d99d2bcce2a6a55d8a8442b9b2b9c77bc; applet metadata identifies Luis Bocanegra and GPL-3.0, interpreted in the existing scope inventory as GPL-3.0-only). Original Aurvi Mind contributions preserve GPL-3.0-or-later; the derived combination is under GPL version 3 with both notices. Upstream project: https://github.com/luisbocanegra/plasma-panel-colorizer. The free-orbit calculation is present, not the logo outline. See LICENSES/GPL-3.0-only.txt and GPL-3.0-or-later.txt. No permission over trademarks or art is asserted.

Historical applet documentation and scripts retain the existing applet license. This new README is CC BY 4.0, attribution AurviOS project. Test harness is GPL-3.0-or-later. Dependencies remain separately licensed and are not distributed here.

## Limits / Límites

- Two QML members remain held in original form: HudPanel.qml (embedded icon source not established) and PulseCore.qml (exact source for copied Aurora formula unresolved). The separately labelled variant of HudPanel in variants/ replaces only the embedded SVG with a system-provided theme icon: it is **not** the original member. open.wav has no accredited permission and is excluded. These missing original pieces prevent claiming a full runnable UI or complete corresponding source.
- Remaining applet members are exact Beta 1 bytes, apart from po/es-recovered.po and the synthetic probe. No real settings, personal data, audio, binary plug-ins, runtime state or signing material are included. The example config contains blank provider keys and a generic local placeholder only.
- po/es-recovered.po is editable reconstruction from the distributed MO. It contains 1327 messages plus header and msgfmt reproduces the exact MO (SHA-256 6eb947c7e163bd69b9cd03b234a259bb4cdd68c843456b8c2e32cbe1846eda32). The historical PO had 9 fewer messages and one different translation. No MO binary is included.
- Historical technical identifiers remain for traceability. The AurviOS identity is not a grant of trademark rights.
- Dependencies: Qt 6 Quick/Shapes/Controls/Layouts/Multimedia/Window, KDE Frameworks 6 Plasma/Kirigami/KI18n/KCoreAddons, and project plugins (org.capsuleos.localupdate, nativepacman, popup, org.capsule.island.sni) not included here. Do not exercise real providers, services or package managers.

## Read and test / Leer y probar

The previously accredited HomeVoice probe can be built against Qt 6 Core/QML and KF6 KI18n/KI18nQml. Use a disposable environment with no network or administrator privileges. Example for Arch Linux, from this directory:

    work=$(mktemp -d)
    mkdir -p "$work/home" "$work/share/locale/es/LC_MESSAGES"
    msgfmt -o "$work/share/locale/es/LC_MESSAGES/plasma_applet_com.leza.capsuleai.mo" po/es-recovered.po
    sha256sum "$work/share/locale/es/LC_MESSAGES/plasma_applet_com.leza.capsuleai.mo"
    c++ -std=c++17 -fPIC -I/usr/include/qt6 -I/usr/include/qt6/QtCore \
      -I/usr/include/qt6/QtQml -I/usr/include/qt6/QtQmlIntegration \
      -I/usr/include/KF6/KI18n -I/usr/include/KF6/KI18nQml \
      tests/probe.cpp -o "$work/probe" -lKF6I18nQml -lKF6I18n -lQt6Qml -lQt6Core
    for lang in en es; do
      HOME="$work/home" XDG_DATA_HOME="$work/share" XDG_DATA_DIRS="$work/share:/usr/share" \
        LANG=en_US.UTF-8 "$work/probe" "$lang" "$work/share/locale" tests/Probe.qml || exit 1
    done

Expected: MO SHA above, PASS CATALOG=en 8 assertions and PASS CATALOG=es 8 assertions. This probe tests the message projection only, not hardware, installation or the full UI. A generic qmltestrunner lacks the explicit KDE localization context needed here.

ES: Esta selección permite leer las fuentes QML/JS, documentación, configuración de ejemplo y reproducir el catálogo español. No constituye un Mind completo: faltan los archivos con permisos pendientes y dependencias de ejecución citadas. Conserva las licencias originales, incluye atribuciones al código de terceros, y no redistribuye imágenes ni sonido de origen incierto. El script histórico de instalación se conserva como fuente, NO debe ejecutarse. Las anteriores pruebas de Inicio y experiencia visual se conservan como evidencias históricas, no se presentan como validación integral de esta selección.
