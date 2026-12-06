extends Node
## Bus d'événements entre systèmes (autoload « Events »).
## Les systèmes restent découplés : le monde, le corps, l'esprit et l'interface ne
## s'appellent pas directement pour ces notifications.

## Le monde a produit un son (perçu par l'esprit s'il est à portée d'oreille).
signal world_sound(position: Vector3, loudness: float, kind: String)
## Un objet est entré dans l'eau (éclaboussure).
signal splash(position: Vector3, strength: float)
## Le propriétaire a envoyé un message.
signal owner_message(text: String)
## Lumi parle (texte complet de la réplique).
signal lumi_said(text: String)
## Une réplique de Lumi commence / se termine (pour la bulle et la bouche).
signal speech_started(text: String, duration: float)
signal speech_finished()
## Une réponse est en cours de préparation (le modèle réfléchit).
signal thinking_changed(active: bool)
## Notification discrète destinée à l'utilisateur (rare).
signal toast(text: String)
## Une sauvegarde vient d'être écrite.
signal saved(ok: bool, duration_ms: float)
## Le panneau d'étude (F1) doit se rafraîchir.
signal insight_updated()
