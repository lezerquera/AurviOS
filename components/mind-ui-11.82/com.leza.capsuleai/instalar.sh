#!/bin/bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
python3 install.py
systemctl --user daemon-reload
systemctl --user enable --now capsule-vigia.timer
printf '%s\n' 'Configura tu proveedor en ~/.config/capsule-agent/config.json. Recarga Plasma para ver el widget actualizado.'
