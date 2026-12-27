<!-- SPDX-License-Identifier: CC-BY-4.0 -->
<!-- SPDX-FileCopyrightText: 2026 Luis Ernesto Zerquera Arcis (AurviOS) -->
# Compilar sin privilegios / Build without privileges

**No ejecutar ni instalar el binario / Do not execute or install the binary.** Se requiere Linux x86_64, GCC 16.2.1 (20260810), binutils, libc y sus encabezados de desarrollo, sha256sum. El adaptador ALPM no es una condición de enlace de este módulo. No usar sudo, pkexec ni scripts de instalación.

Desde la raíz del lote, en un directorio de salida nuevo, sólo para comprobar reproducibilidad:
    mkdir -m 700 build
    gcc -O2 -Wall -Wextra -Werror -march=x86-64 -mtune=generic -fstack-protector-strong -Wl,-z,relro,-z,now source/run.c -o build/run
    sha256sum build/run
    readelf -d build/run

Expected Beta 1 ELF SHA-256:
6f080ce31ae72ce42cacf63161254438a33d71a33577405014730d16ebc4730c

Exact original source SHA-256:
09ddedb0bcf55add034028b9351fa0e32f11d31418f7e6e2e28a65efb2df2ecd

Exact historical rel5 recipe SHA-256:
e34c97b9c1ec6ed927e60fbc6b38eb608e6b4d1c27d4f265168ad280e8cb0664

In the earlier isolated Round 2 build, bubblewrap provided a temporary HOME, no network, read-only source and system toolchain, writable output only, one CPU and a timeout. The original C source, compiled with the same flags from /src/run.c, reproduced the distributed ELF byte-for-byte. The ELF direct NEEDED entry is libc.so.6. Source bytes have not changed in this release review, so this test is not repeated. A different compiler/linker/libc environment may change the hash; compare separately.

The historical recipe in recipes/ is retained to establish origin and compiler flags; it also builds other Native package components not included here. It is a reference, not a standalone build recipe for the whole Native package, and should not be executed. The stand-alone compilation above is the verified scope. The downstream Python executor and Polkit configuration are outside this source module; do not infer delivery of the complete updater.

Original project documentation: CC-BY-4.0; attribution Luis Ernesto Zerquera Arcis (AurviOS), 2026; https://creativecommons.org/licenses/by/4.0/.
