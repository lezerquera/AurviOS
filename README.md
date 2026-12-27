<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# AurviOS — versioned source repository / repositorio de fuentes por versión

**Browse the code directly / Explora el código:** [components](components/) · [configuration](configuration/) · [SHA-256 manifest of browsable files](BROWSABLE-SHA256SUMS). The initial 1,030 files in these folders are byte-identical to the reviewed public source archives. A fifth publication adds 69 checked files; see [additional manifest](FIFTH-SOURCE-SHA256SUMS). This is a progressive publication, not the complete corresponding source of the entire ISO.

**Beta 1 — progressive source release.** Browse the [complete download index, verification and scope](SOURCE-INDEX.md) for additional reviewed archives (Mind backend and UI, Native update, Actions, Vigía/Senses, visual components, installation/welcome/recovery and third-party notices/sources), plus [Mind data and permission details](MIND-DATA-PERMISSIONS.md).

AurviOS is an independent Arch Linux + KDE Plasma desktop project directed by Luis Ernesto Zerquera Arcis. Its local-first assistant, Aurvi Mind, is designed to keep ordinary system operations on the machine without requiring an LLM. Connecting a model for advanced tasks is optional.

This first source selection is intended to let others inspect a real component of Beta 1. It is **not** the complete source of AurviOS, Mind, Island, or the ISO. An exact reference to the distributed release and per-file provenance is provided with each component. The accompanying license applies only to the files identified under it, not to the project as a whole or third-party materials. Commercial use is permitted according to the applicable licenses. The official name, graphics and signing credentials are handled separately; no independent build implies official endorsement.

## Contents / Contenido

- `Mind-HomeVoice-11.82/`: deterministic Home presentation module (GPL-3.0-or-later already declared). The original JS is byte-identical and 26 Spanish messages match the shipped catalog. The isolated tests cover English and Spanish, 8 assertions per language. This is not the complete Mind.
- `Native-run-73/`: original native launcher and historical recipe, GPL-3.0-or-later declarations separated from original bytes; unprivileged construction previously reproduced the shipped ELF exactly. The Python executor and Polkit integration are outside this selection.
- `Native-ALPM-73/`: original ALPM adapter, historical delta and standalone build recipe, GPL-2.0-or-later for project contributions. The exact ELF was previously reproduced independently. Requires the corresponding version of Pacman/libalpm (7.1.0.r9.g54d9411-4); the exact upstream material is distributed separately at [Pacman/libalpm corresponding sources](https://github.com/lezerquera/AurviOS/raw/refs/heads/main/pacman-7.1.0.r9.g54d9411-4-corresponding-source.tar.zst).

The three components are under file-specific licenses, not a global license. See `MAPA-ARCHIVOS.tsv`, component README files, and their license texts.

Download the [initial source selection archive](https://github.com/lezerquera/AurviOS/raw/refs/heads/main/AurviOS-Beta1-source-initial.tar.zst) to inspect and test all listed files. The archive contains the full directory structure of this initial selection. Read the component-specific instructions before testing. Reproduce the checks in an isolated, unprivileged environment. No production installation or release signing keys are required. The versioned upstream supplement is separate from the AurviOS code. Additional component sources and notices will be published as their provenance, licenses and security are reviewed.

For information about AurviOS: https://aurvios.org/ . Feedback and bug reports: https://github.com/lezerquera/AurviOS-Feedback/issues .

## Español

**Beta 1 — apertura progresiva del código.** Consulta el [índice de descargas, comprobaciones y alcance](SOURCE-INDEX.md) con los lotes revisados adicionales.

AurviOS es un proyecto independiente de escritorio sobre Arch Linux y KDE Plasma, dirigido por Luis Ernesto Zerquera Arcis. Aurvi Mind prioriza la asistencia local: las tareas ordinarias del sistema no requieren un LLM; la conexión a un modelo para funciones avanzadas es opcional.

Esta primera selección, deliberadamente pequeña, permite inspeccionar un componente real de Beta 1. **No** es el código completo de AurviOS, Mind, Island ni de la ISO. Cada archivo seleccionado conserva su procedencia, huella y licencia aplicable. Las licencias aquí indicadas no conceden derechos globales sobre otros componentes, marcas ni arte; permiten uso comercial según sus propios términos. El [suplemento de fuentes correspondientes Pacman/libalpm](https://github.com/lezerquera/AurviOS/raw/refs/heads/main/pacman-7.1.0.r9.g54d9411-4-corresponding-source.tar.zst) se ofrece por separado. Se irán incorporando otros componentes tras revisar procedencia, licencias y seguridad.

Consulta las instrucciones específicas y realiza los ensayos en un entorno aislado sin privilegios. No se necesita instalar el sistema ni disponer de claves oficiales.

Web: https://aurvios.org/ . Opiniones e incidencias: https://github.com/lezerquera/AurviOS-Feedback/issues .

---
Text attribution / Atribución del texto: AurviOS project, directed by Luis Ernesto Zerquera Arcis; prepared with AI assistance, 27 December 2026. Original introductory text only: [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). This statement does not relicense any other file.
