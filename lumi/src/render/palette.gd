class_name Palette
## Palette de l'univers de Lumi (valeurs sRGB). Pastel, chaude, jamais saturée.

const PAPER := Color("f7f1e3")
const PAPER_LIGHT := Color("fbf8f1")
const INK := Color("5b4a44")
const INK_DARK := Color("3b2e2a")

const GRASS := Color("b8d6a0")
const GRASS_LIGHT := Color("cde3b4")
const GRASS_DEEP := Color("a3c78d")
const TALL_GRASS := Color("9fc28a")
const PATH := Color("eadcbc")
const SAND := Color("f1e4c4")
const MUD := Color("c9b29e")
const SOIL := Color("d2b494")
const ROCK := Color("d8d2c8")
const ROCK_SHADE := Color("c4bdb4")
const WOOD := Color("caa27f")
const WOOD_LIGHT := Color("dcbb98")
const WOOD_DARK := Color("ad8466")
const BARK := Color("b99377")
const LEAF := Color("a9cf95")
const LEAF_LIGHT := Color("c4e0ad")
const LEAF_DARK := Color("8fbd85")
const PINE := Color("93bf98")
const WATER_SHALLOW := Color("bfe3dc")
const WATER_DEEP := Color("8cc3cf")

const PINK := Color("f4b9c1")
const ROSE := Color("eea0ab")
const CORAL := Color("f2a08f")
const PEACH := Color("f7c9a8")
const BUTTER := Color("f6e3a1")
const SUN_YELLOW := Color("f3d77c")
const LAVENDER := Color("c8b6e2")
const LILAC := Color("d9c6ec")
const SKY_BLUE := Color("a9cfe3")
const MINT := Color("bfe3cf")
const APPLE_RED := Color("e88a86")
const BERRY_BLUE := Color("8ea6d8")
const BERRY_RED := Color("e57f8b")
const MUSHROOM_RED := Color("e99b8f")
const MUSHROOM_CREAM := Color("f6ead6")
const WHITE_PETAL := Color("fdfaf2")

const LUMI_SKIN := Color("fbf3e4")
const LUMI_SCARF := Color("f2a08f")
const LUMI_SPROUT := Color("9ccb8a")
const LUMI_BUD := Color("ffe7a0")
const LUMI_CHEEK := Color("f4a7a3")


## Variante légère et déterministe d'une couleur (pour éviter l'uniformité).
static func vary(c: Color, seed: int, amount := 0.04) -> Color:
	var h := MathX.hash01(seed)
	var s := MathX.hash01(seed * 7 + 3)
	var v := MathX.hash01(seed * 13 + 5)
	return Color.from_hsv(
		fposmod(c.h + (h - 0.5) * amount * 0.5, 1.0),
		clampf(c.s + (s - 0.5) * amount, 0.0, 1.0),
		clampf(c.v + (v - 0.5) * amount, 0.0, 1.0),
		c.a)
