class_name WorldLayout
## Plan du monde de Lumi : relief, zones, chemins, eau. Fonctions pures et déterministes.
##
## Repère : Y vers le haut, nord = -Z, est = +X. Le monde couvre x, z ∈ [-64, 64].
## Ces fonctions sont la « vérité » physique du monde ; l'esprit de Lumi n'y a pas accès :
## il découvre le terrain par la perception.

const HALF := 64.0
const SIZE := 128.0
const WATER_LEVEL := 0.0
const DEEP_DEPTH := 0.38

enum Ground { GRASS, TALL_GRASS, PATH, SAND, MUD, SOIL, ROCK, WOOD, SHALLOW, DEEP }

const GROUND_NAMES := ["herbe", "herbes hautes", "chemin", "sable", "boue", "terre", "roche", "plancher", "eau peu profonde", "eau profonde"]

## Facteur de vitesse de marche réel sur chaque sol (vérité terrain).
const SPEED := [1.0, 0.62, 1.12, 0.82, 0.45, 0.85, 0.9, 1.1, 0.38, 0.0]

const HOME := Vector2(0.0, 7.0)
const MEADOW := Vector2(0.0, -14.0)
const WOODS := Vector2(-34.0, 0.0)
const HILL := Vector2(-2.0, -44.0)
const HILL_RADIUS := 16.0
const HILL_HEIGHT := 3.4
const POND := Vector2(29.0, 29.0)
const POND_RADII := Vector2(11.5, 8.5)
const SPRING := Vector2(12.0, -27.0)
const GARDEN := Rect2(30.0, -17.0, 14.0, 14.0)
const BRIDGE := Vector2(16.2, -9.5)
const STONES := Vector2(18.6, 3.0)

## Ruisseau : de la source au pied de la colline jusqu'à l'étang.
const STREAM: Array[Vector2] = [
	Vector2(12.0, -27.0), Vector2(13.5, -20.0), Vector2(15.8, -12.0), Vector2(16.8, -5.0),
	Vector2(18.2, 3.0), Vector2(20.0, 11.0), Vector2(22.5, 19.5),
]
const STREAM_HALF_WIDTH := 1.25

## Chemins (polylignes). Largeur 1,7 m.
const PATHS: Array = [
	# Nid -> prairie -> pied de la colline -> sommet
	[Vector2(0.0, 5.5), Vector2(0.5, -4.0), Vector2(-0.5, -13.0), Vector2(1.5, -22.0), Vector2(-1.0, -30.0), Vector2(-3.0, -37.0), Vector2(-2.0, -41.5)],
	# Prairie -> pont -> portail du jardin
	[Vector2(0.5, -9.0), Vector2(7.0, -10.5), Vector2(13.0, -9.8), Vector2(19.5, -9.2), Vector2(25.0, -9.6), Vector2(30.5, -9.8)],
	# Nid -> lisière -> clairière du bois
	[Vector2(-1.5, 6.5), Vector2(-9.0, 4.5), Vector2(-17.0, 3.0), Vector2(-25.0, 1.0), Vector2(-31.0, 0.5)],
	# Nid -> plage de l'étang
	[Vector2(1.5, 8.5), Vector2(6.0, 14.0), Vector2(11.0, 20.0), Vector2(15.5, 26.0), Vector2(18.5, 29.5)],
]
const PATH_HALF_WIDTH := 0.85


static func smooth01(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func dist_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func dist_to_polyline(p: Vector2, pts: Array) -> float:
	var best := INF
	for i in pts.size() - 1:
		best = minf(best, dist_to_segment(p, pts[i], pts[i + 1]))
	return best


static func stream_distance(p: Vector2) -> float:
	return dist_to_polyline(p, STREAM)


static func path_distance(p: Vector2) -> float:
	var best := INF
	for path in PATHS:
		best = minf(best, dist_to_polyline(p, path))
	return best


static func pond_norm(p: Vector2) -> float:
	var q := (p - POND) / POND_RADII
	# Rive légèrement irrégulière.
	var ang := atan2(q.y, q.x)
	var wobble := 1.0 + 0.07 * sin(ang * 3.0 + 0.6) + 0.04 * sin(ang * 5.0 + 1.9)
	return q.length() / wobble


## Hauteur brute du terrain (m), avant échantillonnage.
static func height_raw(x: float, z: float) -> float:
	var p := Vector2(x, z)
	# Ondulation douce de base, un peu plus marquée dans le bois.
	var h := 0.32 + (MathX.fbm(x * 0.045 + 3.1, z * 0.045 + 7.7, 3, 11) - 0.5) * 0.9
	var woods_k := 1.0 - smooth01((p.distance_to(WOODS) - 14.0) / 12.0)
	h += woods_k * (MathX.fbm(x * 0.09, z * 0.09, 2, 23) - 0.45) * 0.8
	# Prairie et nid : presque plats.
	var flat_k := maxf(1.0 - smooth01((p.distance_to(MEADOW) - 9.0) / 10.0), 1.0 - smooth01((p.distance_to(HOME) - 4.0) / 6.0))
	h = lerpf(h, 0.34 + (MathX.fbm(x * 0.05, z * 0.05, 2, 5) - 0.5) * 0.25, flat_k)
	# Jardin : plat.
	var g_center := GARDEN.get_center()
	var g_k := 1.0 - smooth01((maxf(absf(x - g_center.x) - GARDEN.size.x * 0.5, absf(z - g_center.y) - GARDEN.size.y * 0.5)) / 4.0)
	h = lerpf(h, 0.4, g_k)
	# Colline au nord, sommet arrondi.
	var dh := p.distance_to(HILL) / HILL_RADIUS
	if dh < 1.0:
		var c := cos(dh * PI * 0.5)
		h += HILL_HEIGHT * c * c * (0.92 + 0.08 * MathX.value_noise(x * 0.2, z * 0.2, 4))
	# Bords du monde : collines douces infranchissables.
	var edge := maxf(absf(x), absf(z)) * 0.7 + Vector2(x, z).length() * 0.3
	h += smooth01((edge - 50.0) / 12.0) * 6.5 * (0.85 + 0.3 * MathX.value_noise(x * 0.08, z * 0.08, 9))
	# Bassin de l'étang.
	var pn := pond_norm(p)
	if pn < 1.25:
		var depth := 1.75 * (1.0 - pn * pn)
		var shore := smooth01((pn - 0.75) / 0.5)
		h = lerpf(h, minf(h, 0.18), 1.0 - shore)
		if pn < 1.0:
			h -= maxf(depth, 0.0) * 1.0
	# Lit du ruisseau.
	var sd := stream_distance(p)
	if sd < STREAM_HALF_WIDTH + 1.6:
		var bank := smooth01((sd - STREAM_HALF_WIDTH * 0.55) / (STREAM_HALF_WIDTH + 1.0))
		var bed := -0.42 - 0.05 * MathX.value_noise(x * 0.7, z * 0.7, 2)
		var near := minf(h, 0.3)
		h = lerpf(bed, lerpf(near, h, smooth01((sd - STREAM_HALF_WIDTH) / 1.6)), bank)
	# Petite vasque de la source.
	var sp := p.distance_to(SPRING)
	if sp < 2.6:
		h = lerpf(-0.5, h, smooth01((sp - 1.1) / 1.5))
	return h


## Type de sol brut (vérité terrain) à partir de la position et de la hauteur.
static func ground_raw(x: float, z: float, h: float) -> int:
	var p := Vector2(x, z)
	if h < WATER_LEVEL - DEEP_DEPTH:
		return Ground.DEEP
	if h < WATER_LEVEL - 0.02:
		return Ground.SHALLOW
	# Plancher du nid (ellipse du plateau, centré 1 m au sud du point HOME).
	if pow((x - HOME.x) / 2.3, 2.0) + pow((z - HOME.y - 1.0) / 1.75, 2.0) < 1.0:
		return Ground.WOOD
	var pd := path_distance(p)
	var path_edge := PATH_HALF_WIDTH + (MathX.value_noise(x * 1.3, z * 1.3, 77) - 0.5) * 0.35
	if pd < path_edge:
		return Ground.PATH
	# Jardin : plates-bandes et potager.
	if GARDEN.has_point(p):
		var lx := x - GARDEN.position.x
		var lz := z - GARDEN.position.y
		if (lx > 1.5 and lx < 5.5 and lz > 1.5 and lz < 12.5) or (lx > 8.5 and lx < 12.5 and lz > 1.5 and lz < 5.5) or (lx > 8.5 and lx < 12.5 and lz > 8.0 and lz < 12.5):
			return Ground.SOIL
	var pn := pond_norm(p)
	# Plage de sable au nord-ouest et à l'ouest de l'étang, boue au sud-est.
	if pn < 1.2 and h < 0.35:
		var ang := atan2(z - POND.y, x - POND.x)
		if ang > PI * 0.15 and ang < PI * 0.85:
			return Ground.MUD
		return Ground.SAND
	var sd := stream_distance(p)
	if sd < STREAM_HALF_WIDTH + 0.7 and h < 0.32:
		if MathX.value_noise(x * 0.8, z * 0.8, 31) > 0.55:
			return Ground.MUD
		return Ground.SAND
	if p.distance_to(SPRING) < 3.2:
		return Ground.MUD
	# Roche au sommet de la colline et sur les bords escarpés.
	if h > 2.9 and MathX.value_noise(x * 0.35, z * 0.35, 41) > 0.55:
		return Ground.ROCK
	if h > 4.0:
		return Ground.ROCK
	# Herbes hautes : taches dans la prairie et en lisière.
	var tall := MathX.fbm(x * 0.11 + 40.0, z * 0.11 - 12.0, 3, 57)
	var meadow_k := 1.0 - smooth01((p.distance_to(MEADOW) - 6.0) / 18.0)
	var woods_edge := 1.0 - absf(p.distance_to(WOODS) - 20.0) / 8.0
	if tall > 0.6 - 0.06 * meadow_k - 0.05 * clampf(woods_edge, 0.0, 1.0) and pd > 2.2 and p.distance_to(HOME) > 6.0:
		return Ground.TALL_GRASS
	return Ground.GRASS


## Couleur peinte du sol (sRGB).
static func ground_color(g: int, x: float, z: float) -> Color:
	var p := Vector2(x, z)
	match g:
		Ground.TALL_GRASS:
			return Palette.TALL_GRASS
		Ground.PATH:
			return Palette.PATH
		Ground.SAND:
			return Palette.SAND
		Ground.MUD:
			return Palette.MUD
		Ground.SOIL:
			return Palette.SOIL
		Ground.ROCK:
			return Palette.ROCK
		Ground.WOOD:
			return Palette.WOOD_LIGHT
		Ground.SHALLOW:
			return Palette.SAND.lerp(Palette.WATER_SHALLOW, 0.5)
		Ground.DEEP:
			return Palette.WATER_DEEP
	# Herbe : plus claire dans la prairie, plus profonde dans le bois.
	var woods_k := 1.0 - smooth01((p.distance_to(WOODS) - 10.0) / 14.0)
	var meadow_k := 1.0 - smooth01((p.distance_to(MEADOW) - 5.0) / 16.0)
	var c := Palette.GRASS.lerp(Palette.GRASS_DEEP, woods_k * 0.8)
	c = c.lerp(Palette.GRASS_LIGHT, meadow_k * 0.55)
	var n := MathX.fbm(x * 0.07, z * 0.07, 2, 19)
	return c.lerp(Palette.GRASS_LIGHT, (n - 0.5) * 0.6 + 0.1)


## Nom de zone (vérité, sert uniquement au panneau d'étude et aux tests).
static func zone_name(x: float, z: float) -> String:
	var p := Vector2(x, z)
	if p.distance_to(HOME) < 6.0:
		return "nid"
	if GARDEN.grow(2.0).has_point(p):
		return "jardin"
	if pond_norm(p) < 1.35:
		return "étang"
	if stream_distance(p) < 4.0:
		return "ruisseau"
	if p.distance_to(HILL) < HILL_RADIUS:
		return "colline"
	if p.distance_to(WOODS) < 22.0:
		return "bois"
	if p.distance_to(MEADOW) < 16.0:
		return "prairie"
	return "lisière"
