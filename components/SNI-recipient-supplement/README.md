<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# AurviOS Beta 1 — Island/SNI recipient source supplement / suplemento de destinatarios

**Partial / parcial.** Corresponds to SNI in capsule-plasmoides-activos-candidate 0.1.0-11.82 x86_64, package SHA256 d5614df30daa1731a61051c43ee0b24da7501690887679250b35cd819cd620f7. It does not cover all of Island or the full package.

## Source / fuente
KDE Plasma Workspace libdbusmenuqt at commit 1337b3ed2bf01acf45ff6eef96393302dec77736 is included statically in libislandsni.so. This supplement bundles nine files (eight C++ library files and one upstream test main.cpp) expressly marked LGPL-2.0-or-later, byte-identical to upstream. Individual SPDX and authors' credits, including Canonical and KDE contributors, are retained. The full original upstream commit archive is indexed in INDEX-UPSTREAM.json (HTTP 200 without authentication when checked; archive itself not downloaded or hashed). Five other upstream files have no specific licence coverage established and are referenced by exact official URL and SHA rather than bundled. The project's GitLab license metadata was empty and the commit's .reuse/dep5 did not cover those paths. No inference of an additional license is made.

Use python fetch-upstream.py NEW_DIRECTORY to retrieve and verify all 14 exact source paths against official URLs, with the single historical CMake change (remove the test subdirectory line) applied only after validating its upstream SHA. The output is material for verification, not a licence grant, installer or build of the shipped plugin. The optional test directory/README was not compiled for the distributed build. Source retrieval may fail if upstream changes availability; the expected hashes remain recorded.

El suplemento incluye nueve archivos upstream explícitamente LGPL-2.0-or-later, preservando avisos de autor y licencia. El índice enlaza los otros cinco archivos en KDE por commit y SHA exactos, sin asignarles licencia no acreditada. El guion permite recuperar y cotejar los 14 archivos y aplicar el único cambio histórico de CMake eliminando la línea de pruebas, sin redistribuir aquí archivos de licencia no aclarada. No constituye autorización adicional ni un instalador.

## Remaining corresponding material / material correspondiente pendiente
The two distributed ELF hashes are b1e406c68fc8f198d8eeed5f7a1ccf89f11a6909616c98ec5c7e35da9c05df9d and 0693d5cc5fe36a14df5bcfa06d9e2d566f751a79fa047c343e337de628112489. The locally owned bridge source, five original relinking objects, generated metadata and recipes have been recovered and a prior isolated relink/Plasma Windowed mock exercise succeeded, but these files are not included until sufficient rights and applicable LGPL section 6 terms are established. No complete corresponding-source delivery or binary identity is claimed by this subset. A recipient can inspect the identified library source and local CMake transformation, not reconstruct the complete combined SNI plugin from this bundle alone.

Los cinco objetos de reenlace, puente propio, metadatos generados y recetas se han recuperado, pero no se incluyen hasta resolver derechos y condiciones aplicables a la sección 6 LGPL. Este conjunto parcial no acredita entrega íntegra ni reconstrucción del módulo combinado. No confundir SNI con Island completo.

Historical package notices are preserved unchanged under historical-package-notices/ to retain attribution. They describe an earlier/private preparation and must not be read as a claim that all corresponding material has already been delivered. The LGPL text is exact from the distributed package. Qt is a separate dynamic dependency. No grant over unrelated own code, marks or assets.

Documentation CC-BY-4.0, attribution Luis Ernesto Zerquera Arcis (AurviOS), 2026; helper script GPL-3.0-or-later. Third-party source and license notices retain their own terms.
