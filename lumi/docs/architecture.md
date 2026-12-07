# LUMI — Architecture technique

> Document de référence de la phase A (audit et architecture). Il décrit les choix faits, leurs
> raisons et les interfaces entre les systèmes. Les résultats mesurés figurent dans
> [`reports/`](reports/) et dans le [README](../README.md) ; ce document ne les anticipe pas.

## 1. Audit de départ

| Élément | Constat | Conséquence |
|---|---|---|
| Machine cible | Galaxy Book3 360, i5 13e gén., 16 Go, Intel Iris Xe, Windows 11 | Rendu léger, IA quantifiée sur CPU, calculs d'apprentissage hors du fil principal |
| Moteur | Godot **4.7.2-stable** (dernière stable au 6 décembre 2026) | GDScript typé ; physique Jolt intégrée ; `AStarGrid2D` natif pour la planification |
| Environnement de développement | Conteneur Linux sans GPU, accès réseau filtré (pas de binaires GitHub, pas de Hugging Face) | Godot compilé depuis les sources officielles ; rendu vérifié en logiciel (Mesa llvmpipe sous Xvfb) |
| Base de données | Godot n'a pas SQLite : extension **godot-sqlite v4.9** (MIT, `compatibility_minimum = 4.7`) | Compilée depuis les sources : `.so` Linux pour les tests, `.dll` Windows par MinGW |
| Modèle de langage | llama.cpp (`llama-server`) + un modèle GGUF quantifié | Processus séparé, protocole HTTP local compatible OpenAI ; remplaçable sans recompiler |
| Fichiers déjà présents dans le dépôt | Boutique HTML sans rapport (`index.html`, `admin.html`) | Laissés intacts ; LUMI vit dans `lumi/` |

## 2. Principes directeurs

1. **Séparer corps, monde et esprit.** Le monde applique des règles physiques ; le corps exécute des
   gestes ; l'esprit ne reçoit que ce que ses sens lui donnent. Aucun système cognitif ne lit
   l'identité « vraie » d'un objet (`kind`), seulement des caractéristiques perçues et bruitées.
2. **Ce qui est appris est appris par l'expérience.** Le développeur fournit des capacités
   motrices (marcher, toucher, pousser, saisir…), des règles physiques et des mécanismes
   d'apprentissage. Il ne fournit ni la liste des objets, ni leurs effets, ni la carte, ni les
   bonnes trajectoires de saut.
3. **Pas de faux apprentissage.** Chaque mécanisme qualifié d'« apprentissage » modifie des
   paramètres à partir de données d'expérience et est couvert par un test qui mesure un
   changement de performance ou de décision.
4. **Honnêteté.** La simulation hors ligne est déterministe et marquée comme simulée ; le modèle
   de langage ne « se souvient » que de ce que la mémoire lui transmet ; les limites sont écrites.
5. **Sobriété.** Un seul modèle de langage, à la demande. Perception à 5 Hz, décisions à ~1 Hz,
   apprentissage par lots dans `WorkerThreadPool`. Rendu « non éclairé » à éclairage maison.

## 3. Vue d'ensemble

```
┌──────────────────────────────── Godot 4.7 (un seul processus) ─────────────────────────────────┐
│                                                                                                │
│  MONDE (src/world)                 CORPS (src/creature)              ESPRIT (src/brain)        │
│  ─ terrain, zones, eau            ─ CharacterBody3D (Jolt)           ─ Perception (rayons)     │
│  ─ entités + propriétés physiques ─ gestes moteurs (verbes)          ─ Carte cognitive          │
│  ─ WorldRules : verbe × propriétés─ animation procédurale            ─ Concepts (prototypes)   │
│    → effets observables           ─ visage dessiné (shader SDF)      ─ Modèle d'effets (MLP×3) │
│  ─ cycle jour/nuit, ambiance      ─ voix-babillage                   ─ Curiosité (désaccord +   │
│                                                                         progrès d'apprentissage)│
│        ▲ percepts (bruités)            ▲ commandes motrices             ─ Émotions, besoins     │
│        └──────────── Perception ◄──────┴──── Exécuteur d'intentions ◄── ─ Décision (utilité + RL)│
│                                                                          ─ Compétences (saut)   │
│                                                                          ─ Mémoires (4 types)   │
│                                                                                                │
│  PERSISTANCE (src/persistence) : SQLite (WAL, transactions, sauvegardes, contrôle d'intégrité) │
│  DIALOGUE (src/dialogue) : NLU locale + constructeur de prompt + client LLM + repli honnête    │
│  INTERFACE (src/ui) : une fenêtre de discussion, une bulle, rien d'autre (F1 : panneau d'étude)│
└───────────────────────────────────────────────┬────────────────────────────────────────────────┘
                                                │ HTTP 127.0.0.1 uniquement (OpenAI-compatible)
                                     ┌──────────▼───────────┐
                                     │ llama-server (option)│  processus séparé, modèle GGUF
                                     └──────────────────────┘
```

Godot n'appelle jamais les fonctions internes du modèle : il envoie un JSON de conversation et reçoit
du texte. Changer de modèle = changer un fichier `.gguf` dans `settings.cfg`. Changer de moteur
d'inférence = pointer vers un autre serveur local compatible (Ollama, LM Studio…).

## 4. Le monde

- **Taille** : 128 m × 128 m (le personnage mesure ~0,6 m). Bords naturels : collines et haies,
  brume couleur papier qui efface l'horizon.
- **Zones** : la prairie (centre), le nid de Lumi (abri ouvert, lit, lanterne, table), le petit
  bois (ouest), l'étang et sa plage (sud-est), le ruisseau avec gué de pierres et pont, le jardin
  clôturé avec pommier et buissons (est), la colline avec le grand arbre et la balançoire (nord).
- **Terrain** : champ de hauteur 129×129 (collision `HeightMapShape3D`), types de sol par cellule
  (chemin, herbe, herbes hautes, boue, sable, eau peu profonde/profonde, roche, terre de jardin,
  plancher). Chaque type a une vitesse de marche réelle différente (vérité terrain du monde).
- **Entités** : chaque objet interactif porte des **propriétés physiques cachées** (masse, rigidité,
  flottabilité, comestibilité et goût, parfum, résonance, ancrage, fragilité, lumière, contenant…)
  et une **apparence perceptible** (teinte, saturation, luminosité, taille, rondeur, élongation,
  planéité, texture, « enraciné », luminescence).
- **Règles** (`WorldRules`) : un verbe appliqué à une entité produit des effets calculés à partir des
  propriétés, et souvent par la vraie physique (impulsion Jolt, chute, flottaison). Aucune
  interaction n'est écrite objet par objet : « pousser » une balle ou une pierre passe par la même
  règle ; c'est la masse et la forme qui changent l'effet.

### Verbes moteurs (composables)

`regarder`, `renifler`, `toucher`, `pousser(force, direction)`, `saisir`, `poser`, `lancer(force)`,
`mordre/manger`, `secouer`, `s'asseoir sur`, `sauter sur`, `sauter dans`, `remplir` (contenant tenu,
près de l'eau), `verser` (contenant plein, sur une cible). Les préconditions motrices (être proche,
avoir les mains libres, tenir un contenant…) font partie du corps ; **les effets ne sont pas connus**
de l'esprit. Les combinaisons (porter un caillou jusqu'à l'eau puis le lâcher, remplir l'arrosoir puis
arroser une fleur) naissent du générateur d'expériences qui assemble verbe + objet + outil.

### Vecteur d'effets observés (sortie du modèle d'effets)

`[déplacement, son, variation de lumière, odeur (±), goût (±), nutrition, dureté ressentie,
transformation, mouillé, but moteur atteint]` — 10 dimensions normalisées.

## 5. Le corps

- `CharacterBody3D` piloté par un contrôleur moteur (vitesse cible, accélération, pente, saut
  balistique, prise d'objet, chute). La vitesse dépend du sol (vérité du monde) et de l'état
  (fatigue, humeur).
- **Animation procédurale par couches**, sans squelette : locomotion (cycle de pas lié à la
  vitesse réelle), posture (assis, couché, accroupi avant un saut), gestes (regarder autour,
  pencher la tête, sursaut, petit bond de joie, épaules tombantes), respiration, clignements.
  Toutes les transitions passent par des ressorts amortis : pas de saut d'une pose à l'autre.
- **Visage dessiné dans un shader** (fonctions de distance signée) : yeux, paupières, pupilles qui
  suivent le regard, sourcils, bouche (ouverture, courbure, largeur), joues roses. Les paramètres
  viennent des émotions et de la parole.

## 6. L'esprit

### 6.1 Perception (5 Hz)
- **Vision** : champ de 140° (périphérie basse acuité jusqu'à 200°), portée 18 m le jour et 7 m la
  nuit (sauf objets lumineux), occlusion par rayons physiques, bruit proportionnel à la distance.
  Produit des percepts : caractéristiques d'apparence, position relative, mouvement.
- **Espace** : à chaque cycle, 40 rayons échantillonnent le sol visible et alimentent la carte
  cognitive (hauteur, couleur du sol, obstacles).
- **Événements** : objet nouveau, objet absent de l'endroit mémorisé, objet retrouvé ailleurs
  (déplacé), conséquences de ses propres gestes.

### 6.2 Carte cognitive (apprise)
Grille 128×128 de cellules de 1 m : inconnue / libre / obstacle / eau profonde, type de sol perçu,
visites. La planification utilise `AStarGrid2D` (natif) sur **cette carte-là**, pas sur une carte
fournie par le moteur : les cellules inconnues sont supposées praticables (hypothèse optimiste), une
collision ou une observation les corrige, et le plan est refait. Le coût de chaque type de sol est
**appris** (temps réel mesuré par mètre), ce qui change les chemins choisis.

### 6.3 Concepts et reconnaissance
Apprentissage incrémental de **prototypes** dans l'espace d'apparence (distance pondérée,
moyennes et variances en ligne). Un percept loin de tout prototype crée un concept nouveau
(nouveauté) ; proche, il est reconnu et met à jour le prototype. Les noms viennent du propriétaire
(« c'est une marguerite » pendant que Lumi la regarde) ; sinon Lumi décrit (« la petite chose ronde
et rouge »). Les instances (objets individuels) sont suivies par position + apparence.

### 6.4 Modèle d'effets (apprentissage automatique supervisé en ligne)
Ensemble de **3 perceptrons multicouches** (entrée : apparence de l'objet + apparence de l'outil
tenu + verbe ; 24 neurones cachés ; sortie : vecteur d'effets). Entraînement par descente de
gradient sur un tampon de rejeu, dans un fil de `WorkerThreadPool`. L'erreur de prédiction donne la
**surprise** ; le **désaccord** entre les trois réseaux mesure ce que Lumi ne sait pas encore.

### 6.5 Curiosité (motivation intrinsèque)
- Nouveauté perceptive (concept inconnu, lieu jamais vu).
- **Incertitude épistémique** (désaccord de l'ensemble, Pathak et al. 2019).
- **Progrès d'apprentissage** par couple (concept, verbe) : baisse de l'erreur récente par rapport
  à l'erreur ancienne (Oudeyer & Kaplan, *Intelligent Adaptive Curiosity*). Ce qui est devenu
  prévisible lasse ; ce qui est aléatoire sans progrès cesse d'attirer.
- Frontières de la carte (zones inconnues proches).
Ces signaux alimentent la génération et l'évaluation des options, pas des animations au hasard.

### 6.6 Besoins et émotions
- **Besoins** (0..1) : énergie, satiété, confort (mouillé), lien social, stimulation.
- **Émotions** : curiosité, joie, tristesse, surprise, frustration, calme, excitation, attachement,
  fatigue. Chacune a une intensité, une demi-vie, une ligne de base (personnalité, besoins, heure),
  et une liste de **causes** horodatées. Elles naissent d'**évaluations** d'événements (nouveauté,
  réussite, échec répété, surprise, retour du propriétaire, calme de l'environnement…).
- **Influence réelle** : pondération des options, température du choix (variété), vitesse et allure
  de marche, posture, visage, ton des réponses. Testée par comparaison de distributions de choix.

### 6.7 Décision
Toutes les ~1 s, ou sur interruption (découverte, message, besoin critique) :
1. **Génération d'options** à partir des connaissances : explorer une frontière, examiner un
   objet, expérimenter (verbe × objet × outil), s'entraîner (saut), manger, dormir, se reposer,
   jouer (exploiter un plaisir appris), aller dans un lieu aimé, se sécher, aller vers le
   propriétaire, flâner, observer, **reprendre une intention interrompue**.
2. **Évaluation** : utilité = termes motivationnels (besoins, curiosité, émotions, personnalité,
   habitudes) + valeur apprise `Q(état, type d'option)` − coût (distance, énergie).
3. **Choix** par softmax dont la température dépend de l'état émotionnel ; bonus d'engagement pour
   l'intention en cours (pas de papillonnage).

Hiérarchie : besoin critique > intention en cours (engagement) > interruption intéressante >
options exploratoires > habitudes > flânerie. Les intentions interrompues vont sur une **pile**
persistante et peuvent être reprises, même après redémarrage.

### 6.8 Apprentissage par renforcement
- **Valeur des options** : Q-learning semi-markovien (SMDP) à approximation linéaire sur des
  caractéristiques d'état (besoins, émotions, heure, type de lieu). Récompense **multi-canal** :
  découverte, réussite d'interaction, exploration, problème résolu, compétence acquise, besoins
  satisfaits, lien social, plaisir sensoriel ; pénalités d'échec et de fatigue.
- **Garde-fous contre la maximisation artificielle** : chaque canal s'habitue (rendement
  décroissant), la curiosité repose sur le *progrès* et non sur l'erreur brute, les récompenses par
  fenêtre de temps sont plafonnées, les besoins (fatigue) font contrepoids.
- **Compétence motrice « sauter sur »** : politique gaussienne contextuelle (contexte = hauteur et
  distance de la cible ; paramètres = vitesse verticale et horizontale à l'impulsion), améliorée
  par **régression pondérée par la récompense** sur ses propres essais physiques. Le taux de
  réussite est mesuré essai après essai, et la compétence se généralise à des cibles nouvelles
  (gué de pierres → raccourci au-dessus du ruisseau).
- **Coûts de déplacement** appris par type de sol → planification plus rapide.

### 6.9 Mémoires
| Mémoire | Contenu | Stockage |
|---|---|---|
| Épisodique | événements marquants (premières fois, réussites, échecs, rencontres), avec valence, intensité, importance, lieu, objets | table `episodes` ; consolidation pendant le sommeil (regroupement, oubli des épisodes faibles) |
| Sémantique | concepts (prototypes, noms, propriétés découvertes), lieux nommés, relations causales observées | `concepts`, `instances`, `places`, `relations` |
| Procédurale | compétences (paramètres de politique, courbes), coûts de sol, valeurs d'options, habitudes | `skills`, `snapshots` |
| Sociale | ce que le propriétaire dit de lui, préférences, moments partagés, conversations | `social`, `messages` |

Un **journal de vie** quotidien est rédigé à partir des épisodes réels (gabarits, aucun fait inventé).
Les métriques d'apprentissage sont historisées (`metrics`) pour comparer Lumi à différents âges.

## 7. Persistance et vie hors ligne

- SQLite en mode WAL, chaque sauvegarde dans **une transaction**. Sauvegarde automatique toutes les
  120 s, sur un moment marquant de l'esprit (au plus toutes les 30 s) et à la fermeture ; écritures
  fréquentes groupées et vidées toutes les 5 s ; `PRAGMA integrity_check` au démarrage ; copie de
  secours quotidienne par `VACUUM INTO` (`LumiDB.backup`, rotation : 5 récentes + 1 par jour sur
  7 jours), restauration automatique si la base est corrompue.
- **Horloge** : temps réel local par défaut (facteur réglable). Au redémarrage, le temps écoulé est
  calculé (borné, protégé contre les retours en arrière de l'horloge système).
- **Simulation hors ligne déterministe** (graine = sauvegarde) : besoins, sommeil, repas pris à des
  sources connues (et réellement consommées dans le monde), repousse des fruits et fleurs,
  décroissance des émotions, manque du propriétaire. Les épisodes produits sont marqués
  `simulated = 1`. **Aucun apprentissage n'a lieu hors ligne** : Lumi n'a rien expérimenté.

## 8. Dialogue

1. **NLU locale déterministe** (fiable, testée) : prénom du propriétaire, noms donnés aux objets et
   aux lieux, préférences, suggestions (« va voir l'étang »), salutations.
2. **Construction du prompt** : préfixe fixe (personnalité, règles : réponses courtes, ne jamais
   inventer de souvenir) puis contexte dynamique (état, émotions, lieu, souvenirs pertinents
   retrouvés par score lexical + récence + importance, faits sociaux, derniers échanges).
3. **Client LLM** : `llama-server` lancé par l'application (priorité normale, fils limités par le
   réglage `threads`, 4 par défaut), connexion `127.0.0.1` uniquement, délai maximal, annulation.
   Sans modèle, un **repli honnête** répond à partir de l'état réel et de la mémoire (phrases
   simples), sans prétendre être un LLM.
4. **Bulle** au-dessus de la tête, texte dévoilé au rythme des syllabes, **babillage** synthétisé
   (une note par syllabe, intonation selon la ponctuation), bouche animée par la même enveloppe.
   Lumi continue son activité pendant qu'il parle.

## 9. Rendu « illustration vivante »

- Matériaux non éclairés + **éclairage maison** (uniformes globaux : soleil, ciel, lanterne) :
  rampe cel à deux tons, ombres teintées chaudes, léger hachurage dans l'ombre, brume vers la
  couleur papier. Rendu identique sur les trois moteurs de rendu de Godot.
- **Contours** en coque inversée, épaisseur irrégulière (bruit) et légère « ébullition » du trait à
  8 images/s, couleur brun chaud.
- **Post-traitement papier** : grain, fibres, vignette crème.
- Ombres « dessinées » : taches douces au pied des objets (pas de cartes d'ombres).
- Palette pastel, fonds crème et blanc cassé, végétation discrète (touffes et fleurs en `MultiMesh`).
- Rendu par défaut : **Compatibilité (OpenGL)**, le plus sûr sur Iris Xe.

## 10. Sécurité et confinement

- L'esprit agit uniquement via les verbes du monde ; aucune action ne touche le système.
- Fichiers : uniquement `user://lumi/` (base, journaux, sauvegardes, réglages).
- Réseau : uniquement `127.0.0.1` vers le serveur d'inférence ; toute autre adresse est refusée par
  le client. Aucun téléchargement automatique : le modèle s'installe par un script lancé
  volontairement par l'utilisateur.
- Les sorties du modèle de langage sont du texte affiché ; elles ne sont jamais exécutées.

## 11. Budget de performance (cible Iris Xe)

| Poste | Budget |
|---|---|
| Rendu | 60 i/s en « moyen » à 1080p (échelle 0,85) ; préréglages bas/moyen/haut |
| Perception + décision + carte | < 1,5 ms par image en moyenne sur le fil principal |
| Apprentissage (MLP, RWR) | fils de travail, lots courts |
| LLM | 1,5–3 Go de RAM selon le modèle, 4 fils, à la demande |
| Base de données | quelques Mo après des semaines ; écriture groupée < 10 ms |

## 12. Objectifs mesurables (critères d'acceptation)

| # | Objectif | Mesure |
|---|---|---|
| M1 | Déplacements réellement 3D, collisions | test : montée de pente, saut (Δy), blocage contre tronc et maison |
| M2 | Autonomie | test : sans aucune entrée, ≥ 1 décision/5 s, ≥ 5 types d'options en 10 min simulées |
| M3 | Apprentissage des effets | test : erreur de prédiction en baisse ; généralisation à un objet jamais vu |
| M4 | L'apprentissage change les décisions | test : un goût désagréable appris réduit le choix « manger » pour ce concept |
| M5 | Compétence motrice | test : taux de réussite du saut, 10 premiers vs 10 derniers essais |
| M6 | Déplacements améliorés | test : temps de trajet répété en baisse grâce aux coûts de sol appris |
| M7 | Mémoire après redémarrage | test en deux processus : un fait appris est réutilisé après relance |
| M8 | Vie hors ligne | test : 8 h simulées → horloge, besoins, monde cohérents et déterministes |
| M9 | Émotions agissantes | test : distribution de choix différente selon l'état émotionnel |
| M10 | Sauvegarde robuste | test : base corrompue → restauration depuis la copie de secours |
