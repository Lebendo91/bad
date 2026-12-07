#!/usr/bin/env bash
# Installation VOLONTAIRE (développement sous Linux) du moteur de langage local de Lumi :
#   - llama-server : build CPU officiel de llama.cpp (github.com/ggml-org/llama.cpp, « Releases »)
#                    -> runtime/llama/ (binaire et bibliothèques dans dist/, lanceur runtime/llama/llama-server)
#   - un petit modèle « instruct » quantifié au format GGUF (Hugging Face) -> models/
# Lumi ne lance jamais ce script et ne télécharge jamais rien tout seul.
# Nécessite : curl, sha256sum, python3 (lecture JSON), unzip ou tar.
set -euo pipefail

LLAMA_REPO="ggml-org/llama.cpp"
UA="lumi-setup-llm"
MODEL="small"
DEST=""
TAG="latest"
SKIP_SERVER=0
SKIP_MODEL=0
FORCE=0

usage() {
	cat <<'EOF'
Utilisation : tools/setup_llm.sh [options]
  --model small|medium  small (défaut) : Qwen2.5-1.5B-Instruct Q4_K_M (~1,1 Go, Apache 2.0)
                        medium : Qwen2.5-3B-Instruct Q4_K_M (~2 Go, licence Qwen Research, non commerciale)
  --dest DOSSIER        dossier de Lumi (défaut : dossier parent de tools/)
  --tag bNNNN           version de llama.cpp (défaut : la dernière publiée)
  --skip-server         ne pas installer llama-server
  --skip-model          ne pas télécharger de modèle
  --force               réinstaller même si les fichiers sont présents
EOF
}

step() { printf '\n==> %s\n' "$*"; }
info() { printf '    %s\n' "$*"; }
ok() { printf '    OK : %s\n' "$*"; }
warn() { printf '    Attention : %s\n' "$*" >&2; }
die() {
	printf '\nERREUR : %s\n' "$*" >&2
	printf 'Corrigez le problème puis relancez : un téléchargement interrompu reprend où il en était.\n' >&2
	exit 1
}
need() { command -v "$1" >/dev/null 2>&1 || die "commande « $1 » introuvable : installez-la (paquet $2)."; }
human() { awk -v b="$1" 'BEGIN { if (b >= 1073741824) printf "%.1f Go", b / 1073741824; else printf "%.0f Mo", b / 1048576 }'; }

while [ $# -gt 0 ]; do
	case "$1" in
	--model | --dest | --tag)
		[ $# -ge 2 ] || die "valeur manquante après $1"
		case "$1" in --model) MODEL="$2" ;; --dest) DEST="$2" ;; --tag) TAG="$2" ;; esac
		shift 2
		;;
	--skip-server) SKIP_SERVER=1; shift ;;
	--skip-model) SKIP_MODEL=1; shift ;;
	--force) FORCE=1; shift ;;
	-h | --help) usage; exit 0 ;;
	*) usage >&2; die "option inconnue : $1" ;;
	esac
done

case "$MODEL" in
small)
	M_REPO="Qwen/Qwen2.5-1.5B-Instruct-GGUF"; M_FILE="qwen2.5-1.5b-instruct-q4_k_m.gguf"
	M_LABEL="Qwen2.5-1.5B-Instruct (Q4_K_M, environ 1,1 Go, licence Apache 2.0)"; M_MIN=$((700 * 1024 * 1024)) ;;
medium)
	M_REPO="Qwen/Qwen2.5-3B-Instruct-GGUF"; M_FILE="qwen2.5-3b-instruct-q4_k_m.gguf"
	M_LABEL="Qwen2.5-3B-Instruct (Q4_K_M, environ 2 Go, licence Qwen Research : usage non commercial)"; M_MIN=$((1500 * 1024 * 1024)) ;;
*) die "modèle inconnu : $MODEL (small ou medium)" ;;
esac
[[ "$TAG" =~ ^[A-Za-z0-9._-]+$ ]] || die "version de llama.cpp invalide : $TAG"
if [ -z "$DEST" ]; then DEST="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"; fi
[ -d "$DEST" ] || die "dossier introuvable : $DEST"
DEST="$(cd -- "$DEST" && pwd)"
[ -f "$DEST/project.godot" ] || ls "$DEST"/Lumi* >/dev/null 2>&1 || warn "ce dossier ne ressemble pas à celui de Lumi : $DEST"
WORK="$DEST/runtime/.telechargement"

free_space_check() { # $1 dossier, $2 octets nécessaires
	local free
	free=$(df -Pk -- "$1" 2>/dev/null | awk 'NR == 2 { print $4 * 1024 }') || return 0
	[ -z "$free" ] || [ "$free" -ge "$2" ] || die "espace disque insuffisant : $(human "$2") nécessaires, $(human "$free") libres."
}

download() { # $1 adresse, $2 fichier .part (reprise si présent)
	local opts=(-fL --retry 3 --retry-delay 2 --connect-timeout 30 --progress-bar -A "$UA" -o "$2")
	if [ -f "$2" ]; then
		curl "${opts[@]}" -C - "$1" && return 0
		warn "reprise impossible : nouveau téléchargement complet."
		rm -f -- "$2"
	fi
	curl "${opts[@]}" "$1" || die "téléchargement impossible : $1"
}

check_file() { # $1 fichier, $2 taille attendue (0 = inconnue), $3 sha256 attendu ("" = inconnu)
	local got
	got=$(stat -c %s -- "$1")
	if [ "$2" -gt 0 ] && [ "$got" -ne "$2" ]; then
		rm -f -- "$1"
		die "taille inattendue ($got octets au lieu de $2) : le fichier a été supprimé."
	fi
	if [ -n "$3" ]; then
		info "vérification de l'empreinte SHA-256..."
		got=$(sha256sum -- "$1" | cut -d' ' -f1)
		[ "$got" = "${3,,}" ] || { rm -f -- "$1"; die "empreinte SHA-256 différente de celle publiée : fichier supprimé."; }
		ok "empreinte SHA-256 conforme"
	else
		warn "aucune empreinte publiée pour ce fichier : seule la taille est vérifiée."
	fi
}

is_gguf() { [ "$(head -c 4 -- "$1" 2>/dev/null)" = "GGUF" ]; }

install_server() {
	step "llama-server (llama.cpp, version CPU)"
	local target="$DEST/runtime/llama" launcher="$DEST/runtime/llama/llama-server"
	if [ -x "$launcher" ] && [ "$FORCE" -eq 0 ]; then
		ok "déjà installé : $launcher (option --force pour réinstaller)"
		return 0
	fi
	local pattern api json line name url size digest tag sha="" archive dist bin rel
	case "$(uname -m)" in
	x86_64 | amd64) pattern='bin-ubuntu-x64\.(zip|tar\.gz)$' ;;
	aarch64 | arm64) pattern='bin-ubuntu-arm64\.(zip|tar\.gz)$' ;;
	*) die "processeur $(uname -m) sans build officiel : compilez llama.cpp puis indiquez le chemin dans [llm] server_exe." ;;
	esac
	api="https://api.github.com/repos/$LLAMA_REPO/releases/latest"
	[ "$TAG" = latest ] || api="https://api.github.com/repos/$LLAMA_REPO/releases/tags/$TAG"
	json=$(curl -fsSL --retry 3 -A "$UA" "$api") || die "impossible de lire les versions de llama.cpp ($api)"
	line=$(printf '%s' "$json" | python3 -I -c '
import json, re, sys
rel = json.load(sys.stdin)
for a in rel.get("assets") or []:
    if re.search(sys.argv[1], a.get("name", "")):
        print("\t".join([a["name"], a.get("browser_download_url", ""), str(a.get("size", 0)),
                         a.get("digest") or "-", rel.get("tag_name") or "-"]))
        break
' "$pattern") || die "réponse de GitHub illisible"
	[ -n "$line" ] || die "aucune archive Linux CPU dans cette version de llama.cpp : essayez --tag, ou compilez llama.cpp."
	IFS=$'\t' read -r name url size digest tag <<<"$line"
	tag=${tag//[^A-Za-z0-9._-]/}
	[[ "$name" =~ ^[A-Za-z0-9._-]+$ ]] || die "nom d'archive inattendu : $name"
	case "$url" in "https://github.com/$LLAMA_REPO/releases/download/"*) ;; *) die "adresse de téléchargement inattendue : $url" ;; esac
	[[ "$digest" == sha256:* ]] && sha="${digest#sha256:}"
	info "version $tag, archive $name ($(human "$size"))"
	free_space_check "$DEST" $((size * 4))

	mkdir -p -- "$WORK"
	archive="$WORK/$name"
	download "$url" "$archive.part"
	check_file "$archive.part" "$size" "$sha"
	mv -f -- "$archive.part" "$archive"

	dist="$target/dist"
	rm -rf -- "$dist"
	mkdir -p -- "$dist"
	case "$name" in
	*.zip) need unzip unzip; unzip -q -o "$archive" -d "$dist" ;;
	*) tar -xzf "$archive" -C "$dist" ;;
	esac
	bin=$(find "$dist" -type f -name llama-server | head -n 1)
	[ -n "$bin" ] || die "llama-server absent de l'archive $name."
	chmod +x -- "$bin"
	rel=$(dirname -- "${bin#"$target"/}")
	[[ "$rel" =~ ^[A-Za-z0-9._/-]+$ ]] || die "arborescence inattendue dans l'archive : $rel"
	# Lanceur : même PID que llama-server (exec), bibliothèques partagées livrées à côté du binaire.
	cat >"$launcher" <<EOF
#!/bin/sh
# Lanceur créé par tools/setup_llm.sh (llama.cpp $tag).
here=\$(CDPATH= cd -- "\$(dirname -- "\$0")" && pwd)
LD_LIBRARY_PATH="\$here/$rel\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
export LD_LIBRARY_PATH
exec "\$here/$rel/llama-server" "\$@"
EOF
	chmod +x -- "$launcher"
	printf 'llama.cpp %s (%s), installé par tools/setup_llm.sh\n' "$tag" "$name" >"$target/VERSION.txt"
	rm -f -- "$archive"
	if ! "$launcher" --version >/dev/null 2>&1; then
		die "llama-server ne démarre pas : $("$launcher" --version 2>&1 | tail -n 3) (vérifiez « ldd $bin »)"
	fi
	ok "llama-server installé dans $target"
}

install_model() {
	step "Modèle de langage : $M_LABEL"
	local dir="$DEST/models" file meta size=0 sha="" others
	file="$dir/$M_FILE"
	mkdir -p -- "$dir"
	if meta=$(curl -fsSL --retry 3 -A "$UA" "https://huggingface.co/api/models/$M_REPO/tree/main" | python3 -I -c '
import json, re, sys
for e in json.load(sys.stdin):
    if e.get("path") == sys.argv[1]:
        oid = (e.get("lfs") or {}).get("oid") or ""
        print(int(e.get("size") or 0), oid if re.fullmatch("[0-9a-fA-F]{64}", oid) else "-")
        break
' "$M_FILE") && [ -n "$meta" ]; then
		read -r size sha <<<"$meta"
		[ "$sha" != "-" ] || sha=""
	else
		warn "taille et empreinte officielles indisponibles (API Hugging Face)."
	fi
	if [ -f "$file" ] && [ "$FORCE" -eq 0 ]; then
		if is_gguf "$file" && { [ "$size" -le 0 ] || [ "$(stat -c %s -- "$file")" -eq "$size" ]; }; then
			ok "déjà présent : $file (option --force pour le retélécharger)"
			return 0
		fi
		warn "fichier présent mais incomplet ou invalide : nouveau téléchargement."
		rm -f -- "$file"
	fi
	free_space_check "$dir" $(((size > M_MIN ? size : M_MIN) + 200 * 1024 * 1024))
	download "https://huggingface.co/$M_REPO/resolve/main/$M_FILE" "$file.part"
	check_file "$file.part" "$size" "$sha"
	if ! is_gguf "$file.part" || [ "$(stat -c %s -- "$file.part")" -lt "$M_MIN" ]; then
		rm -f -- "$file.part"
		die "le fichier reçu n'est pas un modèle GGUF valide : il a été supprimé."
	fi
	mv -f -- "$file.part" "$file"
	ok "modèle installé : $file"
	others=$(find "$dir" -maxdepth 1 -type f -name '*.gguf' ! -name '*mmproj*' -printf '%f\n' | LC_ALL=C sort)
	if [ "$(printf '%s\n' "$others" | grep -c .)" -gt 1 ]; then
		warn "plusieurs modèles dans models/ : en mode auto, Lumi prend le premier par ordre alphabétique ($(printf '%s\n' "$others" | head -n 1)). Pour en imposer un : section [llm], model = \"models/$M_FILE\" dans les réglages."
	fi
}

need curl curl
need python3 python3
need sha256sum coreutils
printf 'Installation du moteur de langage local de Lumi (llama.cpp + modèle GGUF).\n'
printf 'Dossier de Lumi : %s\n' "$DEST"
printf 'Sources : github.com/ggml-org/llama.cpp et huggingface.co. Rien n%cest envoyé.\n' "'"
[ "$SKIP_SERVER" -eq 1 ] || install_server
[ "$SKIP_MODEL" -eq 1 ] || install_model
rmdir -- "$WORK" 2>/dev/null || true
step "Terminé"
info "Au prochain démarrage, Lumi lance llama-server tout seul (réglage [llm] backend = \"auto\", par défaut)."
info "Réglages : ~/.local/share/Lumi/lumi/settings.cfg ; documentation : docs/llm.md."
info "Pour désinstaller : supprimez runtime/llama et models."
