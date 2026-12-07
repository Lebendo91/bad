#!/usr/bin/env bash
# Lance tous les tests automatiques (tests/unit/test_*.gd), sans fenêtre.
# Usage : tests/run_tests.sh [filtre]
set -uo pipefail
cd "$(dirname "$0")/.."
tools/import.sh >/dev/null 2>&1 || true
pass=0; fail=0; failed=()
for t in tests/unit/test_*.gd; do
	name="$(basename "$t" .gd)"
	if [[ -n "${1:-}" && "$name" != *"$1"* ]]; then continue; fi
	out="$(timeout 600 godot --headless --path . --audio-driver Dummy --fixed-fps 60 -s "res://$t" 2>&1)"
	code=$?
	# Une erreur d'exécution GDScript n'interrompt pas toujours le test : la compter comme un échec.
	if [[ $code -eq 0 ]] && grep -q "SCRIPT ERROR" <<<"$out"; then code=99; fi
	if [[ $code -eq 0 ]]; then pass=$((pass+1)); echo "OK    $name"
	else fail=$((fail+1)); failed+=("$name"); echo "ÉCHEC $name (code $code)"; echo "$out" | grep -E "ÉCHEC|SCRIPT ERROR|ERROR|Parse Error" | head -n 20; fi
done
echo "---- $pass réussis, $fail en échec ${failed[*]:-}"
[[ $fail -eq 0 ]]
