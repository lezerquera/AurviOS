# Aurvi Mind · corrective 02 · candidate source supplement

**Version-specific source supplement, prepared for separate publication approval.** Exact version-specific editable deltas for Integration 0.1.0-13.68, Native 0.1.0-78 and Plasmoids 0.1.0-11.87. The project owner has confirmed the enumerated #31.3 contributions under GPL-3.0-or-later, preserving all prior notices and third-party terms; see NOTICE.md. The already published base source materials and their file-specific GPL-3.0-or-later, third-party notices and rights remain unchanged; see SOURCE-MAP.tsv and https://github.com/lezerquera/AurviOS/blob/main/SOURCE-INDEX.md. The included GPL text is retained from the already published corrective-01 supplement; it is not a blanket relicensing of other components.

## Rebuild without privileged actions
1. Obtain the three original **corrective 01** package archives and detached signatures identified by name/hash in PLAN.json (public update repository https://repo.aurvios.org/beta1/x86_64/). Verify the official signatures using the project public key and check the SHA-256 hashes in the plan. No private key is needed. Preserve the old public objects when activating an update so these inputs remain accessible.
2. In a disposable working directory with Python 3, zstd and gettext/msgfmt, run `python -B rebuild.py /folder/with/original/archives /new/output/directory`. The recipe reads the three archive bytes and signatures, applies strictly matching text diffs and builds from the editable ES PO; output is at a new directory, never installed or signed. Archive metadata is deterministic (fixed epoch, modes/owners, compressed MTREE and base/source hash records). `SOURCE-MAP.tsv` links the prior editable sources to their exact package payloads, and `source/` holds the new editable texts. Neither Studio QA nor experimental history/capture nor any new Aurora card assets are included.
3. Compare the three resulting archive SHA-256 values:

- Integration 13.68: `7644fa8d1e807c31afe052decc973d52c89024b14f172e118cfd55175ec22798`
- Native 78: `4514270330262db87462c2430ba415dc6dddfe96fa8595ce95efd1b4ba03bae6`
- Plasmoids 11.87: `02da78ec48ba6aebff9adf8b0cb27f23cf6de21c51d78e1cfdb4ba7521fc49fb`

`catalogs/normalize-order-from-public.diff` documents a pure reordering of three existing PO entries: both forms compile to the same prior MO SHA-256. The subsequent PO patch and complete new PO reproduce the new MO. This is an incremental package rebuild from signed binary baselines and source deltas, not a full independent reconstruction of Beta 1 or its third-party components.

## Español

Este expediente contiene los textos editables y las diferencias reproducibles de tres versiones resolutivas: 13.68/78/11.87. No incluye nuevos recursos gráficos, sonidos, Studio, captura histórica ni la nueva tarjeta visual. Las bases corresponden a las fuentes ya publicadas; el mapa documenta archivo y huella por ruta. Se preservan las licencias y avisos previos; la autorización expresa cubre exclusivamente los aportes enumerados en NOTICE.md, sin cambiar los derechos de obras ajenas. La receta no firma, instala, modifica el sistema ni publica. No constituye reconstrucción completa de la ISO.
