# LUMI — Apprentissage (`src/learning/`)

Modules purement algorithmiques : aucune dépendance au monde, au rendu ou aux autoloads
(seul `MathX` de `src/core` est utilisé). Chacun se teste seul (`tests/run_tests.sh learning`)
et se sérialise en JSON par `to_dict()` / `from_dict()` (champs `format` et `version` ;
`from_dict` renvoie `null` si le format ou la version ne correspond pas). Les grands tableaux
de réels sont encodés en base64 (float32 exacts) : un rechargement redonne des prédictions
identiques au bit près. Graines fixes partout : résultats reproductibles.

## Modules

| Classe | Rôle | API principale |
|---|---|---|
| `Mlp` | perceptron dense, tanh cachées, sortie linéaire, MSE, Adam (AdamW 1e-4, écrêtage du gradient), init de Xavier à graine | `Mlp.new([32, 32, 32, 10], graine)`, `forward(x)`, `train_batch(xs, ys, lr) -> mse`, `mse(xs, ys)`, `gradient(xs, ys)`, `clone()`, `get_params()` |
| `Features` | encodage des percepts (statique) | `appearance(look) -> 14`, `verb_onehot(verbe) -> 13`, `context(d) -> 5`, `input(look, verbe, ctx) -> 32`, `compose(app, verbe, ctx)`, `verb_of(x)` |
| `ReplayBuffer` | anneau des récents + réservoir (algorithme R) des souvenirs sortis de l'anneau | `add(x, y, tag)`, `size()`, `get_x/get_y/get_tag(i)`, `sample(n, rng)`, `indices_with_tag(masque)`, `snapshot()` |
| `EffectModel` | ensemble de 3 `Mlp` (graines et bootstrap différents) : verbe × objet -> 10 effets | `predict(x) -> {mean, var, disagreement}`, `add_sample(x, y, région) -> erreur`, `train_steps(n)`, `train_async(n)`, `poll()`, `wait()`, `cancel()`, `error_history()`, `verb_error(v)`, `region_error(r)`, `stats()` |
| `LearningProgress` | progrès d'apprentissage par région -> récompense intrinsèque | `region_key(verbe, concept)`, `record(région, erreur) -> récompense`, `progress(r)`, `novelty(r)`, `interest(r)`, `boredom(r)`, `top(n)` |
| `ConceptLearner` | concepts en ligne dans l'espace d'apparence, noms appris | `observe(f) -> {concept_id, confidence, created}`, `recognize(f)`, `set_name(id, nom)`, `name_of(id)`, `id_by_name(nom)`, `resolve(id)` |
| `QLearner` | valeur des options, Q-learning SMDP linéaire (traces optionnelles) | `update(φ, option, r, τ, φ', options', terminal)`, `select(φ, options, T, rng)`, `values(φ, options)`, `best`, `probabilities` |
| `JumpSkill` | politique gaussienne contextuelle « sauter sur » + RWR | `propose(c, rng)`, `record(c, a, r, réussite)`, `mean_action(c)`, `success_rate(n)`, `sigma()`, `simulate(c, a)` (physique exacte) |

## Entrées et sorties

- **Entrée du modèle d'effets (32)** = apparence (14 : `c1.rgb`, `c2.rgb`, taille, rondeur,
  élongation, planéité, duvet, brillance, enraciné, lueur ; taille en échelle log 3 cm -> 0,
  3 m -> 1) + verbe one-hot (13, ordre de `WorldRules.VERBS`, vérifié par test) + contexte
  (5 : tient quelque chose, récipient plein, dans l'eau, près de l'eau, nuit).
- **Sortie** : les 10 effets de `WorldRules.Fx` (déplacement, son, lumière ±, odeur ±, goût ±,
  nourriture, dureté, transformation, mouillé, réussite).
- **Erreur suivie** : `add_sample` mesure l'erreur sur l'exemple AVANT de l'apprendre (erreur de
  test en ligne = surprise), lissée globalement, par verbe et par région (`verbe|concept`).
- **Saut** : contexte `(dx, dy)`, action `(power, lift)` ∈ [0, 1]² ; v_h = 0,6 + 2,6·power,
  v_y = 1,6 + 2,6·lift, g = 9,8 (le corps implémente la même physique).

## Algorithmes (résumé)

- **Désaccord** = variance moyenne des 3 réseaux (incertitude épistémique). Bootstrap : chaque
  exemple est vu par chaque réseau avec p = 1 − 1/e.
- **Progrès** : baisse de l'erreur moyenne entre la fenêtre ancienne et la récente (10 + 10),
  moins `noise_z` écarts-types de la différence, divisée par (erreur ancienne + 0,02) -> [0, 1].
  Récompense = clamp(PA + 0,35/√(1+n), 0, 1) × (1 − lassitude) ; la lassitude monte à chaque
  visite (3 %) et retombe quand la région est délaissée (constante : 200 expériences).
- **Concepts** : moyenne et variance de Welford par caractéristique, variance rétrécie vers un a
  priori (σp = 0,06, poids 3, plancher 0,02) ; distance = moyenne des écarts standardisés au
  carré ; nouveau concept si d² > 3 (seuil adaptatif en unités brutes) ; fusion si d² entre
  prototypes < 1 (toutes les 50 observations) ; les noms et anciens identifiants suivent.
- **Q-learning SMDP** : δ = r + γ^τ max Q(s', ·) − Q(s, o), pas normalisé α/(1 + |φ|²).
- **RWR** : moindres carrés pondérés par exp(8·(r − 1)) + ridge vers l'ancien W sur les 120
  derniers essais ; σ = 0,03 + 0,19·exp(−réussites/20).

## Fil de travail (ne jamais bloquer le jeu)

`train_async(n)` clone les 3 réseaux et copie le tampon dans le fil principal (≈ 0,2 ms), puis
entraîne les clones dans `WorkerThreadPool` ; l'avancement et l'annulation passent par un
`Mutex`. Le fil principal appelle `poll()` (par exemple à chaque image) : quand la tâche est
finie, les poids sont échangés dans le fil principal. Un seul entraînement à la fois ; les
expériences ajoutées pendant ce temps servent au suivant. Le calcul est identique à
`train_steps(n)` (même graine -> mêmes poids, vérifié par test). Libérer le modèle annule et
attend la tâche.

## Garanties mesurées (tests, Xeon 2,3 GHz sans GPU)

| Mesure | Résultat |
|---|---|
| Lot de 32 sur [32, 32, 32, 10] (2 442 paramètres) | 2,3 ms ; propagation avant 25 µs |
| Gradient vs différences finies | écart relatif max 0,04 % |
| Régression non linéaire (test) | erreur −98,7 % |
| Effets, nouvelles instances de sortes connues | MSE 0,106 -> 0,0013 (−99 %) ; « verbe seul » : 0,032 |
| Désaccord sorte jamais vue / sortes connues | × 12 |
| Progrès sur une sorte nouvelle | 0,19 en apprenant -> 0,00 maîtrisée ; région déjà sue 0,02 |
| Concepts (6 sortes bruitées) | pureté 100 % (99,3 % avec un bruit doublé), 6 concepts, noms conservés |
| Saut, 15 premiers -> 15 derniers essais (10 graines) | 23 % -> 95 % ; grille de contextes nouveaux 92 % |
| Fil principal pendant `train_async` | max 1,2 ms par image (seuil 4 ms) |

## Limites connues

- Les seuils (nouveauté de concept, erreur de référence du progrès, lassitude) sont réglés sur
  des mondes synthétiques ; à revoir avec la perception réelle (bruit, éclairage de nuit).
- `ConceptLearner` suppose des caractéristiques à peu près indépendantes (variance diagonale)
  et oublie, quand la mémoire est pleine (256), le concept anonyme le moins observé.
- `JumpSkill` : variance d'exploration globale (pas par contexte) ; la physique réelle (corps
  non ponctuel, collisions) peut s'écarter du modèle exact, les essais réels corrigent W.
- `QLearner` : approximation linéaire, donc dépend de caractéristiques d'état bien choisies.
- `poll()` doit être appelé depuis le fil principal ; les classes ne sont pas thread-safe
  (le parallélisme passe uniquement par les clones de `train_async`).
