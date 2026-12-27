# Aurvi Mind · HomeVoice (Beta 1) / Inicio

**ES.** Módulo de presentación determinista de textos de Inicio. Proyecta saludo, cobertura aportada por el llamante, atención y estado de actualización. No mide el equipo, no instala, no obtiene la identidad real, ni ejecuta diagnósticos o modelos. Es una selección autónoma del código editable de Beta 1 (Plasmoides 11.82), no el asistente entero. El JS original se conserva byte por byte. El catálogo PO contiene solo sus 26 mensajes españoles, copiados del catálogo original y cotejados con el MO distribuido; no es una traducción completa de Mind.

**EN.** Deterministic Home presentation module. It projects a greeting, caller-supplied coverage, attention and update status. It does not measure the machine, install updates, retrieve the actual user identity, or run diagnostics or models. This is an independently testable source selection from Beta 1 (Plasmoides 11.82), not the entire assistant. JS is byte-identical; the Spanish PO includes only its 26 original messages, checked against the shipped MO.

## Test in a disposable directory / Prueba en directorio desechable

Requirements / requisitos: C++17 compiler, Qt 6 Core + Qml development headers/libraries, KDE Frameworks 6 KI18n and KI18nQml development headers/libraries and QML plugin, GNU gettext (`msgfmt`). No administrator privileges or network needed.

A generic qmltestrunner does not create the KDE localization context required by the unchanged JavaScript; the provided offscreen probe explicitly calls KLocalization::setupLocalizedContext. The following paths are conventional for Arch Linux; adapt include/library paths on other distributions.

```sh
work=$(mktemp -d)
mkdir -p "$work/home" "$work/share/locale/es/LC_MESSAGES"
msgfmt --check -o "$work/share/locale/es/LC_MESSAGES/plasma_applet_com.leza.capsuleai.mo" po/es.po
c++ -std=c++17 -fPIC -I/usr/include/qt6 -I/usr/include/qt6/QtCore \
  -I/usr/include/qt6/QtQml -I/usr/include/qt6/QtQmlIntegration -I/usr/include/KF6/KI18n -I/usr/include/KF6/KI18nQml \
  tests/probe.cpp -o "$work/probe" -lKF6I18nQml -lKF6I18n -lQt6Qml -lQt6Core
for lang in en es; do
  HOME="$work/home" XDG_DATA_HOME="$work/share" XDG_DATA_DIRS="$work/share:/usr/share" \
  LANG=en_US.UTF-8 "$work/probe" "$lang" "$work/share/locale" tests/Probe.qml || exit 1
done
```
Expected / esperado: PASS CATALOG=en 8 assertions, PASS CATALOG=es 8 assertions. Use an isolated environment; no installation into Plasma or real user settings is required. / Usar un entorno aislado; no instalar en Plasma ni tocar ajustes reales.

## Licensing / Licencias

Historical plugin metadata identifies Leza and declares GPL-3.0+ (SPDX GPL-3.0-or-later). Code and the selected translation preserve that scope; the original JS has not been changed to insert a header. Newly added synthetic test is under GPL-3.0-or-later. This original README is CC-BY-4.0, attribute AurviOS project. See `LICENSES/` and `REUSE.toml`. No logo, icon, configuration, provider, runtime state, full plugin or third-party software is included. These licenses do not grant trademark rights.

The historical metadata identifies Leza as author; it does not supply an individual copyright line, so the original-file annotations do not invent one. The license text is the verbatim GNU GPL v3 at https://www.gnu.org/licenses/gpl-3.0.txt. CC BY 4.0 legal code: https://creativecommons.org/licenses/by/4.0/legalcode.
