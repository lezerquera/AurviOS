# AurviOS Beta 1 — KDE KInfoCenter exact code overlay

This supplement publishes the exact code overlay and historical repackaging recipe for kinfocenter 6.8.4-1.5. Owner authorization for these two specific non-artistic files was recorded December 27, 2026 (project review map 7a0f73c824721d78395ce029dfe106f2f4561f64). It does not grant rights over third-party KDE source, trademarks or embedded artwork.

- aurvios-acerca-v2.patch (exact final delta, including wrap fix): SHA-256 7a3ed15f254482e8bc13951a35a9c9371906f1f357d5233a5f5c65287b430164. Own additions are offered under GPL-3.0-only, selecting the compatible GPL-3.0-only option of the upstream affected files; existing KDE file copyright and SPDX declarations remain unchanged. The grants here are not a relicensing or exclusive claim over upstream material: main.cpp and ui/main.qml retain GPL-2.0-only OR GPL-3.0-only OR LicenseRef-KDE-Accepted-GPL and the original author notices. The full KDE source archive retains its original licensing and notices.
- reempaquetar.py: SHA-256 734415e40ac7d011264a58806f772be51d1574ec93bfd6069d750d87ca90edae, exact Buildinfo recipe hash. Own script GPL-3.0-or-later.
- Both originals preserved byte-for-byte. Sidecar notices do not modify the historical content.

## Correspondence and build context

Published Beta 1 archive: kinfocenter-6.8.4-1.5-x86_64.pkg.tar.zst, SHA-256 5ad280e79ca3a5095d1234a166cdb126b393c8ce6631c225b06b14e9488ebe14. Embedded plugin SHA-256 bef80c2ca1f3ebb0bd61224f29d3994d06df6e4fe2baf1b6fbe75b63c224c4fa. Historical report checked 688 members; only this plugin and three package metadata files differed from the original Arch package.

Retrieve KDE source https://download.kde.org/stable/plasma/6.8.4/kinfocenter-6.8.4.tar.xz (SHA-256 42a806cf7c70a0c8c205d9a77664596f554c4003027a2718d2939057b51198a0), Arch packaging https://gitlab.archlinux.org/archlinux/packaging/packages/kinfocenter/-/archive/6.8.4-1/kinfocenter-6.8.4-1.tar.gz (PKGBUILD SHA-256 0fba3648ff81bbf3964802828edebe9cf20b3d1163af2d56410e3c16e5ebbdb8), and unmodified Arch base package https://archive.archlinux.org/packages/k/kinfocenter/kinfocenter-6.8.4-1-x86_64.pkg.tar.zst (SHA-256 aa457e729d1308aece6099f7618139d079b0fe7d9cafa19fca83055f8d4c3d37). Preserve and check their original signatures, licenses, notices and dependency requirements.

The final patch applies to upstream source; strict source-level application and byte comparison passed against historical final code for all three modified files. Source-file SHA-256 after application:
- kcms/about-distro/src/ui/main.qml: 1a8f836e0598519f8810e5127f6e707a1a57f60c43df0f8737b4d539160decf6
- kcms/about-distro/src/CMakeLists.txt: b29c90e1525976c9113ee6f9bd01fb9716a3821e8c38ce7641bdc8ec4d673fd1
- kcms/about-distro/src/main.cpp: 28c4799becfd73ac6bcbc127adea200ea7a554d1996c99d81c3d2a2d04ab6e6f

Original historical procedure: unpack KDE source; apply patch -p1; place the two original SVG resources in kcms/about-distro/src/ui/; configure CMake Release with -G Ninja -DCMAKE_INSTALL_PREFIX=/usr -DBUILD_TESTING=OFF and build the kcm_about-distro target. The exact repackaging script accepts BASE_ARCH_PACKAGE NEW_PLUGIN EMPTY_OUTPUT_DIRECTORY. Use the matching dependencies from the original Arch build metadata. No build or installation was repeated here.

## Artwork HOLD; optional neutral fixture only

The original embedded resources are excluded: aurvios-logo.svg SHA-256 2126a28e975e7820734537dc711d5347e66394339cbb7ad483e7a2a133d388cc and aurvios-glow.svg SHA-256 df2237ff79510c4d99fa419cdb74a8eb22b56364f709889a4a28d8bfe8c5777e. The neutral-resources/ directory contains two newly made neutral test fixtures (generic abstract lines and transparent background) with the expected filenames and nominal dimensions; they intentionally do not depict the original logo or visual identity. Their XML syntax was checked. For an independent neutral test, copy those two fixtures into kcms/about-distro/src/ui/ after applying the patch and before configuring CMake. Do not assert the original build, original screenshot, identical plugin, or complete corresponding source for the distributed plugin from this neutral test. Do not release the neutral result as official AurviOS 1.5 merely because the historical repackager labels that version; use an isolated test context and distinct candidate version if a binary is subsequently constructed.

## Español

Se publican el parche definitivo y la receta exacta de reempaquetado autorizados por el titular. Se conservan intactos código, atribuciones y SPDX de KDE, con GPL-3.0-only para el aporte propio compatible del parche, y GPL-3.0-or-later para el script propio. Los dos SVG originales permanecen excluidos; las dos alternativas neutrales son únicamente recursos nuevos de ensayo, sin marca ni identidad original. Se ha acreditado la correspondencia de los tres archivos de código modificados, no una compilación nueva ni la reproducción íntegra del plugin distribuido. Las huellas y el procedimiento documentado permiten retomar el trabajo cuando se resuelva la identidad gráfica.
