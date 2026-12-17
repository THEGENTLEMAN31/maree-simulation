class_name MareeHudStyles
extends RefCounted
## Palette, BracketPanel, métadonnées des mondes et fabriques de widgets HUD MARÉE v3.

const PANEL_BG: Color = Color(0.043, 0.067, 0.106, 0.86)
const CYAN: Color = Color("#22d3ee")
const SLATE: Color = Color("#334155")
const INK: Color = Color("#e2e8f0")
const DIM: Color = Color("#94a3b8")
const WARN: Color = Color("#fbbf24")
const RED: Color = Color("#ef4444")
const GREEN: Color = Color("#22c55e")
const NO_BELIEF: Color = Color("#64748b")
const BANNER_S: float = 9.0

const BELIEF_COLORS: Dictionary = {
	"A": Color("#38bdf8"), "B": Color("#f59e0b"), "C": Color("#f472b6"),
	"D": Color("#34d399"), "E": Color("#a78bfa"),
}

# Police d'interface nette à la résolution de la fenêtre (1440×900). Inter est
# chargée en tant que police dynamique (pas de mise à l'échelle d'une bitmap
# fonte → pas de flou). La ressource FontFile est mise en cache par `load()`.
static func sharp_font(_size: int) -> Font:
	var file: FontFile = FontFile.new()
	if file.load_dynamic_font("res://fonts/InterVariable.ttf") != OK:
		return ThemeDB.fallback_font
	var fv: FontVariation = FontVariation.new()
	fv.base_font = file
	fv.variation_opentype = {
		TextServerManager.get_primary_interface().name_to_tag("wght"): 450,
	}
	return fv

const WORLD_META: Dictionary = {
	"immeuble_aubel": {
		"title": "Immeuble Aubel · R+3 Bureaux & Logements",
		"badge": "4 NIVEAUX · R+3",
		"desc": (
			"Immeuble R+3 (4 niveaux empilés) en brique terre cuite & verre : "
			+ "bureaux au RDC, 3 étages L1–L3 reliés par escaliers et 5 issues."
		),
		"accent": "#ea580c",
	},
	"mall_aubel": {
		"title": "Mall Aubel",
		"badge": "2 ÉTAGES · ATRIUM",
		"desc": (
			"Galerie commerciale lumineuse à 2 niveaux, boutiques colorées, "
			+ "atrium central et 5 sorties."
		),
		"accent": "#0d9488",
	},
	"museum_aubel": {
		"title": "Musée Aubel",
		"badge": "GALERIE · ROTONDE",
		"desc": (
			"Hall en basalte sombre, galerie d'art en parquet chêne et rotonde "
			+ "des sculptures à goulot étroit."
		),
		"accent": "#d97706",
	},
	"station_aubel": {
		"title": "Gare / Métro Aubel",
		"badge": "TRANSIT · QUAIS",
		"desc": (
			"Grand hall de métro, portiques de contrôle et quais Nord/Sud "
			+ "balisés à flux rapide."
		),
		"accent": "#eab308",
	},
	"conference_aubel": {
		"title": "Centre de Conférences",
		"badge": "AUDITORIUM · SCÈNE",
		"desc": (
			"Foyer vitré en marbre, grand auditorium à gradins et scène de "
			+ "conférence à dégagements latéraux."
		),
		"accent": "#6366f1",
	},
}


class BracketPanel extends PanelContainer:
	var bracket: Color = Color("#22d3ee")

	func _draw() -> void:
		var s: Vector2 = size
		var l: float = 10.0
		var w: float = 2.0
		var corners: Array = [
			[Vector2(0.0, 0.0), 1.0, 1.0],
			[Vector2(s.x, 0.0), -1.0, 1.0],
			[Vector2(0.0, s.y), 1.0, -1.0],
			[Vector2(s.x, s.y), -1.0, -1.0],
		]
		for c in corners:
			var o: Vector2 = c[0]
			var dx: float = float(c[1])
			var dy: float = float(c[2])
			draw_line(o, o + Vector2(l * dx, 0.0), bracket, w)
			draw_line(o, o + Vector2(0.0, l * dy), bracket, w)


static func style(bg: Color = PANEL_BG, border: Color = SLATE, pad: float = 8.0) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad * 0.75
	sb.content_margin_bottom = pad * 0.75
	return sb


static func panel(brackets: bool = true) -> PanelContainer:
	var p: PanelContainer = BracketPanel.new() if brackets else PanelContainer.new()
	p.add_theme_stylebox_override("panel", style())
	return p


static func label(text: String, font_size: int = 13, color: Color = INK) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_override("font", sharp_font(font_size))
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func button(text: String, toggle: bool = false) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.toggle_mode = toggle
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", sharp_font(12))
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_stylebox_override("normal", style(Color(0.09, 0.13, 0.2, 0.9), SLATE, 7.0))
	b.add_theme_stylebox_override("hover", style(Color(0.12, 0.18, 0.28, 0.95), CYAN, 7.0))
	b.add_theme_stylebox_override("pressed", style(Color(0.08, 0.3, 0.38, 0.95), CYAN, 7.0))
	b.add_theme_stylebox_override(
		"disabled", style(Color(0.07, 0.09, 0.13, 0.7), Color("#1e293b"), 7.0)
	)
	b.add_theme_color_override("font_color", INK)
	b.add_theme_color_override("font_disabled_color", Color("#475569"))
	return b


static func dropdown(width: float) -> OptionButton:
	var o: OptionButton = OptionButton.new()
	o.focus_mode = Control.FOCUS_NONE
	o.custom_minimum_size = Vector2(width, 0.0)
	o.add_theme_font_override("font", sharp_font(12))
	o.add_theme_font_size_override("font_size", 12)
	o.add_theme_stylebox_override("normal", style(Color(0.09, 0.13, 0.2, 0.9), SLATE, 7.0))
	o.add_theme_stylebox_override("hover", style(Color(0.12, 0.18, 0.28, 0.95), CYAN, 7.0))
	o.add_theme_stylebox_override("pressed", style(Color(0.08, 0.3, 0.38, 0.95), CYAN, 7.0))
	o.add_theme_stylebox_override(
		"disabled", style(Color(0.07, 0.09, 0.13, 0.7), Color("#1e293b"), 7.0)
	)
	o.add_theme_color_override("font_color", INK)
	return o


static func esc(t: String) -> String:
	return t.replace("[", "[lb]")


static func str_of(d: Dictionary, key: String, fallback: String = "") -> String:
	var v: Variant = d.get(key, null)
	return fallback if v == null else str(v)
