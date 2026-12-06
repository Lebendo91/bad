#!/usr/bin/env bash
# Réimporte le projet (met à jour le cache des classes globales de .godot/).
# Verrou exclusif : plusieurs terminaux ou agents peuvent travailler en même temps.
set -euo pipefail
cd "$(dirname "$0")/.."
exec flock /tmp/lumi-godot-import.lock godot --headless --path . --import "$@"
