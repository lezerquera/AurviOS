<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# AurviOS Beta 1 · versioned code and source materials

The following downloadable archives contain editable sources, original notices, version-specific manifests and instructions. This is a **progressive source publication**, not a promise that the entire ISO can be rebuilt. The first ISO is `AurviOS-Beta-1-x86_64.iso` SHA-256 `542a6e27562ac5e07a6c329be8f5570536c5cf9dcfb0b3352e235ec2305d65dd`.

| Download | What is available | Limits and evidence |
|---|---|---|
| [Initial source selection](AurviOS-Beta1-source-initial.tar.zst) | Mind HomeVoice 11.82; Native run and ALPM 73 | Exact source, file-specific GPL licenses, 16 isolated HomeVoice assertions; exact historical rebuild of two native ELFs, no privileged runtime test |
| [Pacman/libalpm 7.1.0.r9.g54d9411-4](pacman-7.1.0.r9.g54d9411-4-corresponding-source.tar.zst) | Exact version source/recipe/patches/config/notice supplement, signed upstream tag and prepared source | Material of the exact recipe (825 regular source files and internal links verified), not a new rebuild |
| [Mind UI 11.82](AurviOS-Beta1-mind-ui-11.82.tar.zst) | 53 original payload files, editable reconstructed ES catalog, tests, per-file licenses and source map | Catalog rebuilt byte-identical to distributed MO; 30 QML syntax checks; original open.wav, PulseCore.qml, HudPanel.qml excluded due to outstanding provenance. Separate neutral HudPanel variant is not the distributed source. Not the complete assistant. |
| [Vigía 0.16.13-16 and Senses Integration 13.65](AurviOS-Beta1-vigia-senses.tar.zst) | Vigía C++/QML/shaders MPL-2.0, translation; Senses local service sources and notices | Original artwork excluded; neutral build patch supplied, not newly built. One context module and other Integration dependencies not included here. Historical Vigía reconstruction and exact translation verified; no claim of complete executable identity. |
| [Visual components](AurviOS-Beta1-visual-components.tar.zst) | Island, Orbe, Hub, Pager and Quick plasmoids; Audio Visualizer; WindowTitle; Aurora shader, Panel Colorizer; partial historical panel and SNI sources | Four catalogs reproduced exactly. Includes exact editable files and distinct historic sources. Artwork and unverified inputs held. Island SNI relinking material is incomplete; this archive is not a full rebuild. |
| [Installation configuration](AurviOS-Beta1-installer-config.tar.zst) | Exact public/offline repo configuration, public trust key, release and package inventory | Public key only; no signing keys, build credentials or complete profile recipe. |
| [Calamares 3.4.3 source](AurviOS-Beta1-Calamares-3.4.3-source.tar.zst) | Historical source tar and exact upstream comparisons, notices | 356/356 payload members of Beta1 rel1.2 match historical rel1; exact rel1.2 repackaging recipe not yet recovered. Not a reproducible ISO build. |
| [Installer stock configuration](AurviOS-Beta1-Instalador-CC0.tar.zst) | Seven CC0 configurations, notices | No AurviOS artwork or installer-wide license grant. |
| [Codex CLI 0.172.0-1 supplement](AurviOS-Beta1-Codex-0.172.0-1-supplement.tar.zst) | 13 exact notices, 9 verified upstream source tar archives, 39 select source files for bubblewrap/voice, exact NPM recipe and metadata | Not complete corresponding sources or full dependency replacement instructions. Further material under review. |

| [Mind/Native data permissions and Wayland MIT protocol](AurviOS-Beta1-Mind-Native-Data-Protocol-MIT.tar.zst) | Original protocol XML and generated C/H, MIT notices, source-based data/permissions description | Exact XML/generated protocol and idle-watch ELF verified in isolation; own helper/backend remains awaiting rights review; the document identifies both present and pending paths. |
| [Island/SNI recipient supplement 11.82](AurviOS-Beta1-SNI-11.82-supplement.tar.zst) | Nine exact LGPL KDE files, notices, official source index and verified fetch script | 14/14 upstream paths retrieved/checked without credentials; five unmarked paths URL-only; own bridge/relink objects and §6 terms pending. Not complete corresponding source. |
| [Lockscreen, Klassy and Terminal selection](AurviOS-Beta1-Lockscreen-Klassy-Terminal-selection.tar.zst) | Four exact GPL lockscreen bases, selected Klassy source/notice texts, Terminal upstream notices | Artwork, generated icons and unresolved inputs/recipes excluded; subset not independently buildable. |
| [Polkit 128-2](AurviOS-Beta1-polkit-128-2-source.tar.zst) | Exact upstream source and Arch recipe/three patches | Arch package matches Beta1 byte-for-byte; no Aurora-specific modification; no new build. |
| [KInfoCenter 6.8.4 original upstream source](AurviOS-Beta1-kinfocenter-6.8.4-upstream.tar.zst) | Original KDE upstream source and exact Arch 6.8.4-1 recipe | Beta1 1.5 modifies about-distro plugin; own exact patch/script and two embedded graphical resources are not included. |

**Verification:** [initial SHA-256](DOWNLOADS.sha256) and [second download SHA-256](DOWNLOADS-02.sha256) and [third download SHA-256](DOWNLOADS-03.sha256). Use `sha256sum -c` for the downloaded files. Archives are Zstandard-compressed tar; extract to a disposable directory and follow component instructions. Never run privileged helpers merely to test correspondence.

**Package inventory:** [979 Arch/base packages](BASE-PACKAGES-979.tsv) and [23 specifically reviewed packages](BETA1-PACKAGES-23.tsv), matching the Beta 1 package scope. 600 historical recipe metadata/URL responses were checked; 379 base packages were outside the earlier copyleft filter. Historic binary hashes for base packages are not newly verified, and a link or recipe is not an offer of all corresponding sources.

[Mind data and permissions by source path / Datos y permisos por ruta](MIND-DATA-PERMISSIONS.md) · [SNI upstream fetch verification](SNI-UPSTREAM-VERIFY.txt).

**Still under review:** complete Mind backend and policies, other Senses/Vigía dependencies, installer/Welcome/recovery own code, Proxy, remaining native and packaging/profile sources, official art, SNI relinking, Klassy source/output coverage, Codex remaining corresponding sources and dependency coverage. License scope is per file/component; avoid interpreting a technical identifier containing Capsule as the current product name. We will update the index with additional reviewed releases, not silently claim completeness.

## Español

Estos archivos descargables ofrecen código editable, avisos, manifiestos de versión y las instrucciones disponibles. No constituyen todavía las fuentes completas de la ISO. Cada fila anterior describe el material y sus límites. Las pruebas de reconstrucción históricas se reutilizan únicamente cuando coinciden los insumos. Las recetas, fuentes y recursos de procedencia o derechos pendientes se retienen, sin impedir publicar piezas independientes. Consulta las sumas SHA-256 antes de extraer cada archivo en un directorio de laboratorio. No necesitas claves oficiales ni ejecutar componentes privilegiados.

Mind Local usa las señales y hechos locales del equipo; el módulo HomeVoice solo presenta el estado que recibe. Senses/Vigía usan señales de la máquina, no un LLM. La conexión a un modelo es opcional. Consulta [datos y permisos por ruta del paquete](MIND-DATA-PERMISSIONS.md), que distingue lo publicado de lo pendiente.

Documentación original: AurviOS project · CC-BY-4.0, https://creativecommons.org/licenses/by/4.0/. Proyecto: https://aurvios.org/ · comentarios: https://github.com/lezerquera/AurviOS-Feedback/issues.
