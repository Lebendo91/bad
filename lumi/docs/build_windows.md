# Produire l'exécutable Windows

LUMI s'exporte en **un seul `Lumi.exe`** (données du jeu intégrées) accompagné de la bibliothèque
SQLite. Le préréglage d'export est fourni : `export_presets.cfg`, préréglage **« Windows Desktop »**.

| Réglage | Valeur |
|---|---|
| Plateforme, architecture | Windows Desktop, `x86_64` |
| Mode | release (sans débogage) |
| Paquet de données | intégré à l'exécutable (`binary_format/embed_pck = true`) |
| Rendu | Compatibilité (OpenGL 3.3), réglage du projet ; ni ANGLE ni Direct3D 12 exportés |
| Exclus | `tests/*`, `docs/*`, `tools/preview_*`, `tools/measure_*`, `scenes/preview_*` |
| Inclus en plus | l'extension SQLite (`addons/godot-sqlite`) : sa `.dll` Windows est copiée à côté de l'exe |
| Sortie | `build/windows/Lumi.exe` (le dossier `build/` est ignoré par git : aucun binaire versionné) |

## 1. Prérequis

- **Godot 4.7.2**, version standard (pas « .NET ») : <https://godotengine.org/download>.
- Les **modèles d'exportation 4.7.2** (« export templates ») : dans l'éditeur, *Éditeur → Gérer
  les modèles d'exportation… → Télécharger et installer*. Ils s'installent dans
  `%APPDATA%\Godot\export_templates\4.7.2.stable\` (Linux : `~/.local/share/godot/export_templates/`).

## 2. Exporter

**Avec l'éditeur** : ouvrir `lumi/project.godot`, puis *Projet → Exporter…*, choisir
« Windows Desktop », *Exporter le projet…*, décocher *Exporter avec le débogage*, enregistrer sous
`build/windows/Lumi.exe`.

**En ligne de commande** (Windows ou Linux), depuis le dossier `lumi/` :

```
godot --headless --path . --import
mkdir build/windows          (PowerShell : mkdir build\windows)
godot --headless --path . --export-release "Windows Desktop" build/windows/Lumi.exe
```

La première commande importe le projet (cache `.godot/`, enregistrement de l'extension SQLite) :
indispensable sur une copie neuve du dépôt. Le chemin de sortie est relatif au dossier du projet.

## 3. Ce qui est produit

```
build/windows/
  Lumi.exe                                          exécutable + données du jeu
  libgdsqlite.windows.template_release.x86_64.dll   SQLite (obligatoire, à garder à côté)
```

Sans la `.dll`, Lumi démarre mais vit **sans mémoire durable** (message dans le journal).

## 4. Dossier à distribuer (et modèle de langage facultatif)

Une fois exporté, Lumi cherche le serveur de langage et le modèle **à côté de l'exécutable**
(`Config.base_runtime_dir()` : dossier de `Lumi.exe` dans la version exportée, dossier du projet
depuis l'éditeur) :

```
Lumi\
  Lumi.exe
  libgdsqlite.windows.template_release.x86_64.dll
  tools\setup_llm.ps1          à copier depuis lumi/tools/ (facultatif)
  runtime\llama\               créé par le script : llama-server.exe et ses .dll
  models\                      créé par le script : un fichier .gguf
```

Le script s'installe par défaut dans le dossier parent de `tools\` (il accepte un dossier qui
contient `Lumi.exe` ou `project.godot`), d'où cette disposition :

```
powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup_llm.ps1
```

Ce qu'il télécharge, d'où et quelle taille : voir le [README](../README.md#modèle-de-langage-facultatif)
et [llm.md](llm.md). Lumi ne lance jamais ce script et ne télécharge rien lui-même. Choisir un
dossier où l'utilisateur peut écrire (par exemple `Documents\Lumi`), pas `C:\Program Files`.

## 5. Où vivent les données

`config/use_custom_user_dir = true` et `config/custom_user_dir_name = "Lumi"` : `user://` désigne
`%APPDATA%\Lumi\`, et Lumi n'écrit que dans `user://lumi/`, soit **`%APPDATA%\Lumi\lumi\`** :
`lumi.db` (+ `lumi.db-wal`), `backups\`, `logs\lumi.log`, `logs\llama-server.log`, `settings.cfg`.
Le moteur Godot y ajoute son propre journal (`%APPDATA%\Lumi\logs\`). Rien n'est écrit à côté
de l'exécutable. Sous Linux, le même dossier est `~/.local/share/Lumi/lumi/` (vérifié).

## 6. Premier lancement sous Windows

L'exécutable n'est pas signé : Windows SmartScreen peut afficher « Windows a protégé votre
ordinateur ». *Informations complémentaires → Exécuter quand même*. Il faut un pilote graphique
gérant OpenGL 3.3 (c'est le cas de l'Iris Xe avec les pilotes Intel à jour).

## 7. Vérifications faites lors de la préparation de la version 0.1.0

Faites le 7 décembre 2026, sous Linux, avec un modèle d'export **compilé depuis les sources** de
Godot 4.7.2 (MinGW-w64, GCC 13 : `scons platform=windows target=template_release arch=x86_64
use_mingw=yes angle=no vulkan=no d3d12=no accesskit=no`). Les modèles officiels conviennent aussi :
ils contiennent en plus Vulkan et Direct3D 12, inutilisés par le rendu Compatibilité.

| Vérification | Résultat |
|---|---|
| Export en ligne de commande (après `--import`) | réussi en 4 s, sans erreur ni avertissement |
| `Lumi.exe` | 82,3 Mo, PE32+ x86-64, sous-système « Windows GUI » ; données du jeu intégrées : 0,74 Mo (paquet en fin de fichier, signature `GDPC`) |
| `libgdsqlite.windows.template_release.x86_64.dll` | 3,2 Mo, copiée à côté de l'exe par l'export |
| Contenu du paquet | scripts compilés présents (`.gdc`, `main.tscn`, extension SQLite) ; aucun chemin de `tests/`, `docs/`, `tools/preview_*`, `tools/measure_*`, `scenes/preview_*` |
| Dépendances de `Lumi.exe` (`x86_64-w64-mingw32-objdump -p`) | uniquement des bibliothèques de Windows : ADVAPI32, AVRT, CRYPT32, DWrite, GDI32, HID, IMM32, IPHLPAPI, KERNEL32, OLEAUT32, SHCORE, SHELL32, SHLWAPI, USER32, WINMM, WS2_32, WSOCK32, bcrypt, dwmapi, msvcrt, ntdll, ole32 et trois ensembles `api-ms-win-*` de Windows 10 ; aucune DLL tierce (bibliothèques MinGW liées statiquement) |
| Dépendances de la DLL SQLite | KERNEL32, msvcrt |
| Lancement sous Windows | **non vérifié** : ni Windows ni Wine dans l'environnement de préparation. À faire sur le PC cible : premier lancement, discussion, F1, fermeture puis relance (les souvenirs sont restaurés), présence de `%APPDATA%\Lumi\lumi\lumi.db` |
