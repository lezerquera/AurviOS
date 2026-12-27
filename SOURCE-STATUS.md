<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# Source availability / Disponibilidad de fuentes

Release: AurviOS Beta 1, `AurviOS-Beta-1-x86_64.iso` SHA-256 `542a6e27562ac5e07a6c329be8f5570536c5cf9dcfb0b3352e235ec2305d65dd`. This repository grows by versioned, checked components. It does not currently establish complete corresponding source for the entire ISO.

| Component | Scope | Evidence |
|---|---|---|
| Mind HomeVoice 11.82 | Exact JS and 26 selected ES messages, synthetic tests | 8 EN + 8 ES assertions; not entire Mind |
| Native run 73 | Exact C source and historical recipe | Exact historical ELF reconstruction; no privileged runtime test |
| Native ALPM 73 | Exact C source, delta, isolated build recipe | Exact historical ELF reconstruction; no privileged runtime test |
| Pacman/libalpm 7.1.0.r9.g54d9411-4 | Separate versioned source attachment | Official signed tag, recipe, patches, configuration and prepared source verified; not rebuilt Pacman |
| Other proprietary-project and upstream components | Under review | Source completeness, exact-version provenance, licensing and artwork may differ per file |

## Español
El repositorio crece por componente y versión. El código no es una licencia global del sistema, los gráficos o las marcas. Las pruebas de reconstrucción del lanzador/ALPM son históricas y sus insumos no cambiaron. Los materiales correspondientes de Pacman/libalpm se ofrecen como suplemento independiente; no afirmamos reproducibilidad de Pacman ni de la ISO completa. Otras partes se incorporarán según procedencia, licencias y seguridad, con límites documentados.

Original documentation / documentación original: AurviOS project, CC-BY-4.0, https://creativecommons.org/licenses/by/4.0/.
