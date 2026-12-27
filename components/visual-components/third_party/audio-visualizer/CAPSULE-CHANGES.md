# Capsule Audio Visualizer 0.2.1 (experimental)

Fix: resolve the legacy blue-and-white palette to Orbe colors at rendering time, even when Plasma retains old instance configurations. Other custom palettes and original outer white frame remain unchanged. CAVA unchanged.

# Capsule Audio Visualizer 0.2.0 (experimental)

Based on Plasma Audio Visualizer 3.6.1 by Luis Bocanegra (GPL-3.0).

- 0.1.0 original Capsule frame preserved **without modifications**.
- Colors are the four original stops used by Orbe Creciente button in `main.qml`: `#40FFA6` (0), `#4DD8FF` (0.35), `#A666FF` (0.7), `#FF66D9` (1).
- Bars are default (previous package default was Wave); rounded ends retained.
- Slow four-color cycle for factory Orbe palette only. This is **not** synchronization with Orbe's compiled shader; existing user-selected palettes remain static and editable.
- Migrates exactly the prior 0.1.0 factory blue palette to Orbe colors, while preserving other user-selected lists.
- CAVA, all 3 presentation modes, frame geometry, config interfaces and other plasmoids untouched.

Scope and limits: static inspection only; cannot establish live KDE/CAVA runtime validation.
Attribution and full GPL license retained. No source from Orbe has been modified or bundled.
