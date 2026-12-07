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

## 5. Performances attendues (mesurées sur un processeur de serveur, à confirmer sur le PC cible)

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
- La compréhension par le modèle (section 9) ne produit que des **données** lues par du code :
  étiquette prise dans une liste fermée, champs bornés, et tout nom, objet ou lieu extrait doit
  figurer dans le message du propriétaire (sinon il est retiré). Une demande ne fait que poser une
  requête à l'esprit, qui décide seul s'il peut et veut la faire.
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
(intentions, règles), `LlmNlu` (compréhension par le modèle), `Language` (lexique et niveau de
parole), `FallbackTalk` (repli), `SnapshotView` (lecture tolérante de l'état de l'esprit),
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

Tests : `tests/run_tests.sh dialogue` (dont `test_dialogue_language`), `tests/run_tests.sh nlu`,
`tests/run_tests.sh ui` (faux serveur compatible OpenAI en GDScript ; aucun vrai modèle n'est
nécessaire). Évaluation sur un vrai modèle : section 9. Aperçu de
l'interface : `scenes/preview_ui.tscn` (captures dans `tests/out/`).

## 9. Compréhension et langage qui grandit

### Compréhension en deux étages (`LlmNlu`)

1. **Règles d'abord** (`Nlu`) : si elles reconnaissent une intention avec ses champs (prénom, nom
   enseigné, « viens », « regarde », « au dodo », « joue », « tu te souviens… », « ça va ? »,
   « au revoir », ou une salutation, un compliment, un reproche courts), le résultat sert tout de
   suite, sans appel au modèle (`LlmNlu.rules_suffice`). Une demande suivie d'un groupe nominal
   (« approche-toi de l'arbre ») passe au modèle, qui sait en extraire la cible.
2. **Sinon, si le modèle est prêt** : une requête courte (température 0, 96 jetons au plus, délai
   de 8 s mesuré en temps réel) avec `response_format: {type: "json_schema", …}`. La réponse
   `{categorie, detail, extrait, sentiment, taux_certitude}` est lue par un analyseur tolérant
   (texte autour, bloc ```` ```json ````) puis convertie au **même format** que `Nlu.parse`
   (`intent`, `intents`, `slots`, `name`, `sentiment`, `confidence`… plus `source: "llm"`).
   Les noms des champs sont choisis pour que l'ordre alphabétique, imposé par la grammaire que
   llama-server tire du schéma, soit aussi l'ordre logique (catégorie d'abord, certitude à la fin).
3. **Repli** : réponse illisible, échec ou délai dépassé → résultat des règles. Une seule requête à
   la fois ; Lumi « réfléchit » (`Events.thinking_changed`) pendant la compréhension et la réponse.

Intentions ajoutées : `ask_about_lumi` (ce qu'il aime, préfère…), demandes `eat`, `jump`,
`go_place`, `approach` (en plus de `come_here`, `look`, `sleep`, `play`), `request` (demande non
comprise), `teach_place`, `teach_word`, `preference` (`target`, `liked`), `owner_mood` (`word`),
`chitchat` (bavardage). Les questions sur ce que Lumi fait, ressent ou se rappelle deviennent
`whats_up`, `how_are_you`, `memory_question`.

Garde-fous : extrait absent du message (comparaison en minuscules, sans accents ni article, au
pluriel près) → retiré ; étiquette inconnue ou certitude < 0,45 → `chitchat` ; prénom invraisemblable
→ `chitchat` ; cohérence : une question « sur Lumi » doit s'adresser à lui (tu, ton, Lumi…),
« je suis + humeur » parle du propriétaire, un bavardage du modèle laisse la place à l'intention
des règles.

Branchement sur l'esprit : les nouvelles demandes posent une requête (`Social.REQUEST_TTL`) ;
`Mind.option_for_request` sait aller à un lieu connu (`go_place`, par nom ou genre : nid, eau…),
s'approcher d'un objet dont il connaît le nom (`approach`), sauter sur un support grimpable proche
(`jump`), manger une chose qu'il sait nourrissante (`eat`). Sinon `on_owner_message` renvoie
`request_ok: false` et une raison (« tu ne connais pas cet endroit »), la requête est retirée et
la réponse le dit honnêtement. « Ici, c'est la clairière » nomme le lieu connu le plus proche.

### Langage qui grandit (`Language`)

- **Lexique** : ≈ 120 premiers mots d'un tout-petit (je, tu, oui, non, encore, manger, dormir, eau,
  joli, peur, content, là…), plus les mots entendus du propriétaire (connus à la 2e occurrence,
  dans deux messages différents), plus, tout de suite, les noms enseignés, les mots expliqués, le
  prénom du propriétaire et les noms de concepts appris par l'esprit. Comparaison par racine
  (minuscules, sans accents, terminaisons courantes retirées : « mangeons », « mangé » → « mang »).
  Instantané `language` du MemoryStore, écrit après chaque échange qui change quelque chose,
  relu au démarrage (`Dialogue.setup`).
- **Niveau** (0 à 4) : le plus haut niveau dont les deux seuils sont atteints (mots appris hors
  base / échanges) : 1 → 6 / 5, 2 → 30 / 40, 3 → 100 / 250, 4 → 250 / 1000. Un niveau atteint
  n'est jamais perdu.

| Niveau | Parole | Mots au plus | Mots inconnus tolérés |
|---|---|---|---|
| 0 | babil | 2 | 0 % |
| 1 | mots juxtaposés | 4 | 10 % |
| 2 | petites phrases sans subordonnée | 6 | 15 % |
| 3 | phrases simples | 12 | 20 % |
| 4 | bavard mais bref | 20 | 25 % |

- **Avec le modèle** : la fin du prompt de réponse donne ce que Lumi a compris, ce que l'esprit
  fait de la demande, le style du niveau et au plus 150 mots permis (mots grammaticaux, puis les
  plus pertinents : message courant, état, noms appris, mots récents et fréquents). La réponse est
  coupée proprement à la longueur du niveau ; si la proportion de mots inconnus (hors mots que le
  propriétaire vient d'écrire) dépasse le seuil, un 2e essai plus strict (température 0,3, mots à
  éviter), puis le repli.
- **Sans modèle** : la réplique de `FallbackTalk` passe par `Language.simplify(text, niveau)`
  (mots connus, juxtaposés aux niveaux 0-1, une proposition au niveau 2). L'avis « pas de modèle
  installé » reste entier.
- **Moments** (journal, `Mind.note_moment`) : « J'ai appris un nouveau mot : … », « Je parle un
  peu mieux : … ». Le carnet F1 affiche le niveau et le nombre de mots connus.

### Évaluation sur un vrai modèle

```
godot --headless --path . -s res://tools/eval_llm_nlu.gd --url=http://127.0.0.1:PORT/v1
```

Options : `--llm-only` (le modèle analyse aussi ce que les règles comprennent), `--no-replies`,
`--detail` (sortie brute du modèle). 42 phrases (fautes de frappe, langage oral) ; l'outil affiche
la précision (intention et champs attendus), les faux champs, les champs inventés rejetés, la
latence, puis quelques réponses de Lumi à chaque niveau.

Mesures (7 décembre 2026, Qwen2.5-1.5B-Instruct Q4_K_M, llama-server, 4 fils de processeur,
≈ 16 jetons/s, machine sans autre charge) :

- précision globale 39/42 (93 %) ; étage modèle 26/29 (90 %), 13 phrases comprises par les règles ;
- 1 faux champ (« tu kiffes l'eau ? » → cible « kiffes »), 1 champ manquant, 2 champs inventés
  rejetés par les garde-fous, 0 réponse inexploitable ;
- latence de compréhension : moyenne 2,2 s, max 2,7 s ; en alternance avec les réponses (cache
  de préfixe perdu entre les deux prompts) : moyenne 1,9 s, max 2,1 s ; réponse : 2,2 à 3,3 s ;
- erreurs restantes : « tu kiffes l'eau ? » et « quelle heure il est chez toi ? » pris pour
  « comment ça va », « une flaque, c'est… » pris pour un nom d'objet au lieu d'un mot expliqué.

Exemples de réponses (même état : Lumi observe une fleur près de l'étang) : niveau 0 « Fleur ! »,
niveau 1 « Je vais regarder. », niveau 2 « Je vais bien, merci Camille. », niveau 3 « Je vais
observer cette fleur. », niveau 4 « Je suis en train d'observer une fleur. Elle est très jolie et
je suis heureux. » Un modèle de cette taille invente parfois une petite action (« je me promène
près de l'étang ») : le contrôle porte sur le vocabulaire et la longueur, pas sur la vérité de
chaque phrase.

Comparaison avec **Qwen2.5-3B-Instruct Q4_K_M**, même machine, même outil : précision identique
(39/42, 93 %), 0 faux champ, 2 champs manquants, 1 réponse inexploitable ; latence de compréhension
moyenne 3,7 s (max 8,0 s), réponses 4,3 à 7,6 s, soit environ 1,7 fois plus lent. Ses réponses aux
bas niveaux sonnent plus « enfant » (niveau 1 : « Je regarde fleur. ») et collent mieux à l'état
réel (« Je regarde une fleur près de l'étang. »). **Choix par défaut : le 1.5B** (même compréhension,
réponses deux fois plus rapides) ; le 3B (`-Model medium`) si le PC le supporte sans gêner le jeu.

Pendant les essais, une consigne sans exemples classait « tu veux bien venir près de moi ? » en
question ; un schéma `anyOf` (une variante par catégorie) était mal traduit en grammaire (catégorie
absente) : d'où l'objet plat, tous champs obligatoires, et des exemples dans la consigne.

