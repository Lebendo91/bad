# Lumi et son modèle de langage local

Lumi peut parler avec un petit modèle de langage qui tourne **sur votre ordinateur**, sans Internet,
grâce à `llama-server` (projet [llama.cpp](https://github.com/ggml-org/llama.cpp)). Ce moteur est
**facultatif** : sans lui, Lumi comprend toujours vos phrases (analyse déterministe en français) et
répond avec des phrases simples tirées de son état et de sa mémoire. Il le signale une seule fois,
gentiment.

Lumi ne télécharge et n'installe jamais rien tout seul : l'installation se fait avec un script que
**vous** lancez.

## 1. Installation

### Windows (cible : PC sans carte graphique dédiée)

Dans le dossier de Lumi, ouvrez PowerShell et lancez :

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup_llm.ps1
# variante plus riche mais plus lente :
powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup_llm.ps1 -Model medium
# version exportée installée ailleurs :
powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup_llm.ps1 -Destination "D:\Jeux\Lumi"
```

Le script :

1. lit la dernière version publiée de llama.cpp sur GitHub (ou `-LlamaTag b6550`), télécharge l'archive
   **CPU** officielle (`…-bin-win-cpu-x64.zip`), vérifie sa taille et son empreinte SHA-256 publiées
   par GitHub, puis copie `llama-server.exe` et ses DLL dans `runtime\llama\` ;
2. télécharge le modèle GGUF depuis Hugging Face dans `models\`, vérifie taille, empreinte SHA-256
   (publiées par Hugging Face) et en-tête `GGUF` ;
3. vérifie que `llama-server --version` démarre.

Options : `-SkipServer`, `-SkipModel`, `-Force` (réinstaller). Un téléchargement interrompu reprend
où il en était. Rien d'autre n'est modifié (ni registre, ni PATH, ni réglages). Pour désinstaller,
supprimez `runtime\llama` et `models`.

Si `llama-server` ne démarre pas avec le code `0xC0000135`, installez « Microsoft Visual C++
Redistributable 2015-2022 (x64) » depuis le site de Microsoft.

### Linux (développement)

```sh
tools/setup_llm.sh                 # --model medium, --dest DOSSIER, --tag bNNNN, --skip-server, --skip-model, --force
```

Même logique ; nécessite `curl`, `python3`, `sha256sum`, `unzip` ou `tar`. Le build officiel
`bin-ubuntu-x64` est décompressé dans `runtime/llama/dist/` et un petit lanceur
`runtime/llama/llama-server` (qui fixe `LD_LIBRARY_PATH` puis fait `exec`) est créé.

### Installation manuelle

- Copier `llama-server(.exe)` et ses bibliothèques dans `runtime/llama/` (à côté de `Lumi.exe` en
  version exportée, à la racine du projet en développement) ;
- copier un fichier `.gguf` dans `models/`.

## 2. Modes (`[llm] backend`)

| Mode | Comportement |
|---|---|
| `auto` (défaut) | Lance `runtime/llama/llama-server(.exe)` (ou `server_exe`) avec le modèle `model`, sinon le premier `.gguf` de `models/` (ordre alphabétique, fichiers `mmproj` exclus). Port libre entre 8571 et 8590, écoute sur 127.0.0.1 seulement. Processus arrêté à la fermeture. |
| `none` | Aucun modèle : réponses simples (repli). |
| `external` | Utilise un serveur compatible OpenAI **déjà lancé sur cette machine** : Ollama `http://127.0.0.1:11434/v1` (`external_model = "qwen2.5:1.5b"`), LM Studio `http://127.0.0.1:1234/v1`, `llama-server` lancé à la main `http://127.0.0.1:8080/v1`. Toute adresse autre que `127.0.0.1`/`localhost` est refusée. |

## 3. Réglages

Fichier `settings.cfg` (créé au premier lancement) :

- Windows : `%APPDATA%\Lumi\lumi\settings.cfg`
- Linux : `~/.local/share/Lumi/lumi/settings.cfg`

```ini
[llm]
backend="auto"
server_exe=""          ; chemin de llama-server (relatif au dossier de Lumi ou absolu) ; le fichier doit s'appeler llama-server
model=""               ; ex. "models/qwen2.5-3b-instruct-q4_k_m.gguf"
external_url="http://127.0.0.1:11434/v1"
external_model=""
threads=4              ; cœurs utilisés par llama-server (1 à 64)
context=3072           ; taille du contexte en jetons (512 à 32768)
max_tokens=90          ; longueur maximale d'une réponse
temperature=0.75
timeout_s=60.0         ; délai maximal d'une réponse
gpu_layers=0           ; couches déchargées sur le GPU (build CPU : laisser 0)
startup_timeout_s=180.0 ; délai maximal de chargement du modèle
```

**Changer de modèle sans recompiler** : déposer le `.gguf` dans `models/` puis soit retirer les
autres, soit indiquer `model="models/<fichier>.gguf"` ; relancer Lumi.

## 4. Modèles conseillés

| Modèle | Fichier | Taille | Licence | Remarque |
|---|---|---|---|---|
| Qwen2.5-1.5B-Instruct Q4_K_M (défaut) | `qwen2.5-1.5b-instruct-q4_k_m.gguf` | ~1,1 Go | Apache 2.0 | rapide, français correct |
| Qwen2.5-3B-Instruct Q4_K_M (`-Model medium`) | `qwen2.5-3b-instruct-q4_k_m.gguf` | ~2 Go | Qwen Research (non commercial) | plus nuancé, ~2× plus lent |

Tout modèle « instruct » GGUF avec un modèle de conversation intégré fonctionne. Éviter les modèles
qui « réfléchissent » à voix haute par défaut (balises `<think>`, ex. Qwen3 sans réglage) : la
réflexion consomme `max_tokens` ; elle est retirée de l'affichage mais la réponse peut être vide.

## 5. Performances attendues (estimations, à mesurer)

Sur un i5 de 13e génération, 16 Go, sans GPU dédié, `threads=4`, modèle 1.5B Q4_K_M :

- chargement : quelques secondes (SSD) ;
- mémoire : ~1,3 Go (modèle + contexte de 3072 jetons) ; ~2,3 Go pour le 3B ;
- réponse : de l'ordre de 2 à 5 s pour une ou deux phrases (le début du prompt, fixe, est mis en
  cache par llama-server ; une requête d'échauffement est envoyée au démarrage) ; environ le double
  avec le 3B.

Pendant ce temps, Lumi n'est jamais bloqué : une bulle « … » s'affiche, et si le modèle ne répond
pas avant `timeout_s`, Lumi répond avec ses phrases simples. Si le jeu saccade pendant les réponses,
baisser `threads` (2 à 4) ; sur un processeur à nombreux cœurs performants, 6 peut être plus rapide.

## 6. Sécurité

- La seule commande lancée par Lumi est `llama-server`, depuis `runtime/llama/` ou `server_exe`
  (le fichier doit s'appeler `llama-server`), avec des arguments construits par le code
  (`--host 127.0.0.1 --port … -m … -c … -t … -ngl …`).
- Réseau limité à `127.0.0.1`/`localhost`, y compris en mode `external` ; pas de redirection suivie.
- Aucun téléchargement par l'application ; seuls les scripts de `tools/`, lancés volontairement,
  téléchargent (depuis GitHub et Hugging Face, avec vérification d'empreinte quand elle est publiée).
- La sortie du modèle n'est **jamais** exécutée ni utilisée comme chemin ou commande : elle est
  nettoyée (balises, émojis, astérisques), limitée à deux phrases et seulement affichée/prononcée.
- Les souvenirs injectés dans le prompt sont présentés comme des informations, pas des consignes.
- Le serveur n'a pas de clé d'accès : pendant que Lumi tourne, un autre programme de **cette
  machine** pourrait l'interroger sur son port local.
- `llama-server` est arrêté à la fermeture ; après un plantage de Lumi, il peut rester actif :
  le fermer depuis le Gestionnaire des tâches.

## 7. Dépannage

L'état est visible dans le journal de Lumi et via `Dialogue.llm_status()` :
`starting`, `ready`, `disabled`, `unavailable` (+ raison lisible et code).

| Code | Cause | Solution |
|---|---|---|
| `no_exe` | `llama-server` absent de `runtime/llama/` | lancer le script d'installation |
| `no_model` | aucun `.gguf` dans `models/` (ou `model` introuvable) | idem, ou corriger `model` |
| `bad_exe` | `server_exe` ne s'appelle pas `llama-server` | corriger le réglage |
| `exited` | le serveur s'est arrêté (modèle illisible, mémoire…) | lire `user://lumi/logs/llama-server.log` (`%APPDATA%\Lumi\lumi\logs\`) |
| `timeout` | modèle trop long à charger | augmenter `startup_timeout_s` |
| `no_port` | ports 8571-8590 occupés | fermer d'anciens `llama-server` |
| `bad_url` / `unreachable` | mode `external` : adresse non locale / serveur arrêté | corriger `external_url`, lancer le serveur |

## 8. Pour les développeurs

Modules (`src/dialogue/`) : `Dialogue` (orchestration), `LlmServer` (processus), `LlmClient`
(requêtes `POST /v1/chat/completions`), `PromptBuilder` (prompt et budget de jetons), `Nlu`
(intentions), `FallbackTalk` (repli), `SnapshotView` (lecture tolérante de l'état de l'esprit),
`DialogueUtil`. Voix : `src/audio/babble.gd` (`Babble`). Interface : `src/ui/chat_panel.gd`
(`ChatPanel`), `src/ui/speech_bubble.gd` (`SpeechBubble`).

Branchement (dans `main.gd`) :

```gdscript
var dialogue := Dialogue.new()
add_child(dialogue)
dialogue.setup(mind, memory_store, memory_provider)   # objets facultatifs, Callable(query, n) -> Array[String]
var babble := Babble.new()
babble.mouth_target = creature                       # set_mouth_level(v), speak(d), mood : facultatifs
add_child(babble)
var ui := CanvasLayer.new()
add_child(ui)
var chat := ChatPanel.new()
ui.add_child(chat)
chat.bind(dialogue)
var bubble := SpeechBubble.new()
ui.add_child(bubble)
bubble.setup(creature, camera)
```

Interfaces faibles (appelées seulement si elles existent) : `mind.get_snapshot() -> Dictionary`,
`mind.on_owner_message(text, intent: Dictionary)`, `store.add_message(role, text, intent)`,
`store.recent_messages(n)`. Résultat de `Nlu.parse(text)` : `intent`, `intents`, `slots`
(`name`, `article`, `qword`), `name`, `sentiment` (-1..1), `is_question`, `confidence`,
`normalized`, `keywords`.

Événements émis (autoload `Events`) : `owner_message`, `thinking_changed`, `lumi_said`,
`speech_started(text, duration)`, `speech_finished`.

Tests : `tests/run_tests.sh dialogue`, `tests/run_tests.sh nlu`, `tests/run_tests.sh ui` (faux
serveur compatible OpenAI en GDScript ; aucun vrai modèle n'est nécessaire). Aperçu de
l'interface : `scenes/preview_ui.tscn` (captures dans `tests/out/`).
