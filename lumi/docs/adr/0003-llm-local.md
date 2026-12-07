# ADR 0003 — Modèle de langage local via `llama-server`, avec repli honnête

- **Statut** : accepté
- **Date** : 2026-12-06

## Contexte
La conversation doit rester locale, sans service distant, sur un CPU i5 sans GPU NVIDIA. La
mémoire de Lumi ne doit pas dépendre du contexte d'un modèle de langage.

## Décision
- `llama-server` (llama.cpp) lancé par l'application, API compatible OpenAI, **127.0.0.1
  uniquement**, priorité basse, fils limités, délai maximal et annulation.
- Le modèle (fichier `.gguf` quantifié) est installé **volontairement** par l'utilisateur avec un
  script fourni ; l'application ne télécharge jamais rien seule.
- Une NLU locale déterministe extrait d'abord les faits (prénom, noms d'objets, suggestions) ; la
  mémoire et l'état réel construisent le prompt ; la réponse n'est que du texte affiché.
- Sans modèle, `FallbackTalk` répond simplement à partir de l'état et de la mémoire réels, sans
  prétendre être un modèle de langage.

## Conséquences
- Lumi fonctionne entièrement sans modèle ; le modèle ne fait qu'enrichir la formulation.
- La qualité des réponses dépend du modèle choisi (voir `docs/llm.md`).
