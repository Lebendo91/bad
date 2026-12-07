# ADR 0002 — Rendu illustré maison plutôt que l'éclairage standard

- **Statut** : accepté
- **Date** : 2026-12-06

## Contexte
Direction artistique : illustration animée (traits d'encre fins et irréguliers, pastels doux,
fond crème façon papier, cel/toon), surtout pas de réalisme. L'éclairage PBR standard et les
ombres en temps réel coûtent cher sur GPU intégré et tirent vers le réalisme.

## Décision
- Matériaux non éclairés ; l'éclairage est calculé dans nos shaders à partir d'**uniformes
  globaux** (`lumi_sun_dir`, `lumi_sky_color`, `lumi_lamp_*`, `lumi_night`…) pilotés par
  `DayNight` : rampe cel à deux tons, ombres teintées chaudes, hachures légères, brume couleur
  papier.
- Contours en coque inversée, épaisseur irrégulière et « ébullition » du trait à 8 images/s.
- Ombres dessinées (taches au pied des objets), pas de cartes d'ombres.
- Post-traitement papier (grain, fibres, vignette) ; particules et faune dessinées.
- Aucun asset externe : maillages générés par code, sons synthétisés, une police libre (Delius, OFL).

## Conséquences
- Rendu cohérent et peu coûteux (72 à 199 appels de dessin selon le point de vue).
- Tout nouvel objet doit utiliser les shaders maison pour rester dans le style.
