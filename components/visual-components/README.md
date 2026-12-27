<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# AurviOS Beta 1 — desktop source selection / fuentes del escritorio
This source selection covers reviewed visual components of Beta 1; it is not a complete source tree for the ISO, nor a reproducible installation. All copied distributed payload files retain their exact bytes. The source selection excludes private backup files, signing material, compiled ELF/QSB/MO files, official artwork and unrelated system configuration. Names containing Capsule remain technical identifiers needed for compatibility.
Esta selección cubre componentes visuales revisados de Beta 1, no el código completo ni una instalación reproducible. Se conservan los bytes de cada archivo distribuido, las licencias existentes y sus atribuciones. Se excluyen los respaldos históricos, ejecutables compilados, claves, identidad gráfica oficial y configuración ajena. Los identificadores Capsule son identificadores técnicos existentes.

| Component / componente | Beta 1 scope and license / alcance |
|---|---|
| plasmoids/ | Package capsule-plasmoides-activos-candidate 0.1.0-11.82, five applets Hub, Island, Orbe, Pager and Quick. Existing metadata GPL-3.0+ preserved, not a new blanket grant. Four ES PO catalogs reproduce the distributed MO byte-for-byte. Does not include Mind or native SNI. |
| aurora-shader/ | Recovered original Aurora GLSL source; five Beta 1 QSB copies have matching historical hash. New GPL-3.0-or-later sidecar under approved policy. Recompiling with another Qt qsb version need not yield the distributed bytes. |
| third_party/audio-visualizer/ | capsule-audio-visualizer 0.1.0-9: complete 43-file editable package payload, based on Luis Bocanegra Plasma Audio Visualizer v3.6.1. Existing GPL-3.0-only and per-file SPDX retained. error.svg is exact official upstream (not AurviOS branding). |
| third_party/windowtitle/ | Existing org.kde.windowtitle.Fork 0.7.1-1 within plasmoides 11.82. Metadata GPLv2 and original GNU GPLv2 text retained; no assumption of or-later. |
| third_party/panel-colorizer/ | capsule-visual-engine 0.1.0-8. Reviewed QML/config/translation source and historical exact R7 plugin inputs; vendor GPL-3.0-only and applicable per-file LGPL-2.1+/GPL-2.0+ retained. Not all image assets are included; no complete rebuild claimed. |
| historical/paneles-cpp/ | Historical RC3 QML/patch/source notice for centered and elastic containment; GPL-2.0-or-later scope, per-file precedence. Current package 0.1.0-6 native ELF source/recipe correspondence not closed; this is a historical subset, not its certified corresponding source. |
| third_party/island-sni/ | Partial explicit LGPL-2.0-or-later KDE libdbusmenuqt source from exact fork commit, not full module/current corresponding source. Missing required CMake/XML coverage, own bridge/object permissions and five relinking objects remain held. |

## Rights and scope
Existing third-party copyright notices and licenses remain in their individual source and metadata. There is no blanket licensing of all packages, art, logos, names or service infrastructure. Read each component's notice. Source code under free-software licenses permits commercial use under its own terms; “AurviOS” official identity remains separate.
Licencias y derechos de terceros se conservan por componente. No se aplica una licencia global a marcas, gráficos, nombres o infraestructura. El uso comercial de código libre se rige por su licencia. Véase BUILD.md para verificaciones limitadas.

Original project documentation under CC-BY-4.0, attribution AurviOS project, 2026. https://creativecommons.org/licenses/by/4.0/.
