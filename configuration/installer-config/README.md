# AurviOS Beta 1 · Installer and package configuration evidence
These files describe the original public Beta 1 disk image SHA-256
`542a6e27562ac5e07a6c329be8f5570536c5cf9dcfb0b3352e235ec2305d65dd`.
They are a source/configuration supplement, not an installer, new ISO,
release signature, or complete reproducible build.

## English
- `beta1-inventory/pkglist.x86_64.txt` is the complete package inventory
  recorded in the definitive cut. `PACKAGE-EVIDENCE.json` pins the exact archives
  in this review and identifies historical package recipe hashes where present.
  These hashes do not imply that the recipes have been recovered.
- `capsule-repository-config/` records the exact HTTPS repository and the
  separate local mirror path used by the live image. Live and installed Aurvi
  entries both require package and repository database signatures. Do not
  replace those requirements with optional signatures.
- `capsule-keyring/` contains the publicly distributed signing certificate,
  trust entry and revocation list. There is no private signing key, QA trust
  store or key installation action here. Compare the primary fingerprint
  `5AD7512DAA8DAC76B3388918007A9CBD66E083E9` with independently published
  AurviOS release material before trusting an obtained copy; a checksum from
  this same supplement is not independent trust.
- `capsule-release/etc/os-release` is the historical release text with the
  original compatibility IDs, not a new branding or code license.
- To verify this supplement without privileges, run `sha256sum -c SHA256SUMS`
  from its root. The files are not installation instructions. Do not copy
  them onto an existing system or import the key just to check them.
- Actual media build: this cut used the already constructed Archiso-derived
  boot image; it rebuilt the SquashFS payload (Zstandard level 8, 1 MiB
  blocks), inserted its digest and complete package list, replayed both BIOS
  and UEFI boot records, and verified unchanged kernel/initramfs and boot
  paths. Reproducing it additionally needs the exact base, corresponding
  Archiso/Syslinux/EFI inputs and templates, the full signed package closure,
  and reviewed metadata/xattrs. Those are not present in this supplement.
  Earlier profiles and private build paths are not presented as Beta 1 inputs.
- Held: installer, Calamares patch/recipe closure, recovery, Welcome source,
  and exact Archiso reconstruction materials are under separate review.
  This set is not a claim that corresponding source obligations are complete.
  No rights over logo, Aurora artwork or third-party assets are conveyed.

## Español
- `beta1-inventory/pkglist.x86_64.txt` es el inventario completo del corte
  definitivo. `PACKAGE-EVIDENCE.json` identifica las bolsas exactas y la
  huella histórica de receta cuando constaba en ellas, no su recuperación.
- `capsule-repository-config/` conserva la configuración pública HTTPS y
  separa la ruta local de la sesión Live. Ambas entradas de Aurora/AurviOS
  requieren firmas de los paquetes y de la base. No se deben hacer opcionales.
- `capsule-keyring/` contiene el certificado de firma que se distribuyó
  públicamente, la entrada de confianza y la lista de revocación. No incluye
  clave privada, anillo QA ni instalador. Antes de confiar en una copia,
  coteja `5AD7512DAA8DAC76B3388918007A9CBD66E083E9` con material oficial
  publicado por separado; la suma de este anexo no establece su confianza.
- `capsule-release/etc/os-release` conserva los IDs de compatibilidad tal
  como salieron en la ISO, no concede marca ni licencias nuevas.
- Ejecuta `sha256sum -c SHA256SUMS` desde esta carpeta sin privilegios para
  verificar el anexo. Verificar no requiere instalar nada ni importar la clave.
- Construcción real: el corte reaprovechó un medio de arranque derivado de
  Archiso, regeneró SquashFS (Zstandard nivel 8, bloques de 1 MiB), incorporó
  su huella e inventario, reprodujo las entradas BIOS/UEFI y cotejó kernel,
  initramfs y rutas de arranque. La base exacta, insumos correspondientes de
  Archiso/Syslinux/EFI, cierre de paquetes firmados y metadatos/xattrs revisados
  son requisitos aún no resueltos por este anexo. No se confunde un perfil
  histórico ni el ensamblador privado con una receta reproducible de Beta 1.
- No incluye instalador, cierre fuente de Calamares, recovery, Welcome ni el
  perfil completo; siguen revisándose aparte. No cubre por sí solo las
  obligaciones de fuentes correspondientes, ni concede marca o arte.
