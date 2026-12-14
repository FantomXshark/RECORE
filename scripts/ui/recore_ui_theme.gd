class_name RecoreUITheme
extends RefCounted
## RE:CORE / Part 8: shared palette and Theme builder for the main menu,
## settings panel and Archive UI.
##
## Palette: deep navy background, violet and teal neon accents, warm gold for
## highlights - the same colours the base hub, the core crystal and the icons
## of the game already use. Fonts: a monospace system font (Cascadia Mono /
## Consolas / JetBrains Mono / Courier New, falling back to the engine font),
## which gives the interfaces the "technological terminal" look.

const COLOR_BG_DEEP := Color("05070f")
const COLOR_BG := Color("0b1322")
const COLOR_PANEL := Color(0.047, 0.078, 0.141, 0.97)
const COLOR_PANEL_BORDER := Color(0.373, 0.878, 0.831, 0.55)
const COLOR_BUTTON := Color(0.063, 0.110, 0.192, 0.94)
const COLOR_BUTTON_HOVER := Color(0.090, 0.176, 0.275, 0.98)
const COLOR_BUTTON_PRESSED := Color(0.074, 0.196, 0.227, 0.98)
const COLOR_BUTTON_DISABLED := Color(0.039, 0.067, 0.118, 0.75)
const COLOR_BUTTON_BORDER := Color(0.235, 0.369, 0.561, 0.9)
const COLOR_BUTTON_BORDER_HOVER := Color(0.373, 0.878, 0.831, 1.0)
const COLOR_TEXT := Color(0.843, 0.890, 0.957, 1.0)
const COLOR_TEXT_BRIGHT := Color(0.925, 0.980, 1.0, 1.0)
const COLOR_TEXT_DIM := Color(0.624, 0.706, 0.831, 0.92)
const COLOR_TEXT_DISABLED := Color(0.361, 0.427, 0.545, 0.9)
const COLOR_ACCENT_TEAL := Color("5fe0d4")
const COLOR_ACCENT_TEAL_BRIGHT := Color("a8f6ee")
const COLOR_ACCENT_PURPLE := Color("a78bfa")
const COLOR_ACCENT_VIOLET := Color("7c5cff")
const COLOR_ACCENT_GOLD := Color("ffd27d")
const COLOR_DANGER := Color("ff8a7a")
const COLOR_GOOD := Color("7cf0c8")
const FONT_NAMES: Array[String] = [
	"Cascadia Mono", "Consolas", "JetBrains Mono", "DejaVu Sans Mono",
	"Liberation Mono", "Courier New", "monospace",
]


## Builds a fresh Theme with the RE:CORE monospace font, palette and widget
## styles. Assign it to the root Control of a menu (children inherit it).
static func make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font = make_font()
	theme.default_font_size = 16

	theme.set_stylebox("normal", "Button", button_style(COLOR_BUTTON, COLOR_BUTTON_BORDER, 1))
	theme.set_stylebox("hover", "Button", button_style(COLOR_BUTTON_HOVER, COLOR_BUTTON_BORDER_HOVER, 2))
	theme.set_stylebox("pressed", "Button", button_style(COLOR_BUTTON_PRESSED, COLOR_ACCENT_TEAL, 2))
	theme.set_stylebox("hover_pressed", "Button", button_style(COLOR_BUTTON_PRESSED.lightened(0.08), COLOR_ACCENT_TEAL_BRIGHT, 2))
	theme.set_stylebox("disabled", "Button", button_style(COLOR_BUTTON_DISABLED, Color(0.16, 0.24, 0.36, 0.7), 1))
	theme.set_stylebox("focus", "Button", focus_style())
	theme.set_color("font_color", "Button", COLOR_TEXT)
	theme.set_color("font_hover_color", "Button", COLOR_TEXT_BRIGHT)
	theme.set_color("font_pressed_color", "Button", COLOR_ACCENT_TEAL_BRIGHT)
	theme.set_color("font_hover_pressed_color", "Button", COLOR_ACCENT_TEAL_BRIGHT)
	theme.set_color("font_focus_color", "Button", COLOR_TEXT_BRIGHT)
	theme.set_color("font_disabled_color", "Button", COLOR_TEXT_DISABLED)
	theme.set_font_size("font_size", "Button", 18)
	theme.set_constant("outline_size", "Button", 0)

	theme.set_color("font_color", "Label", COLOR_TEXT)
	theme.set_font_size("font_size", "Label", 16)

	theme.set_stylebox("panel", "PanelContainer", panel_style())
	theme.set_stylebox("panel", "Panel", panel_style())
	theme.set_stylebox("panel", "TooltipPanel", tooltip_style())
	theme.set_color("font_color", "TooltipLabel", COLOR_TEXT)
	theme.set_font_size("font_size", "TooltipLabel", 13)

	# Sliders: thin track, teal fill and a small bright grabber.
	theme.set_stylebox("slider", "HSlider", slider_track_style())
	theme.set_stylebox("grabber_area", "HSlider", slider_fill_style())
	theme.set_stylebox("grabber_area_highlight", "HSlider", slider_fill_style())
	theme.set_icon("grabber", "HSlider", make_grabber_icon(COLOR_ACCENT_TEAL, 18))
	theme.set_icon("grabber_highlight", "HSlider", make_grabber_icon(COLOR_ACCENT_TEAL_BRIGHT, 20))
	theme.set_icon("grabber_disabled", "HSlider", make_grabber_icon(COLOR_TEXT_DISABLED, 18))

	# Thin scrollbars for the Archive reader.
	theme.set_stylebox("scroll", "VScrollBar", scrollbar_track_style())
	theme.set_stylebox("grabber", "VScrollBar", scrollbar_grabber_style(COLOR_BUTTON_BORDER))
	theme.set_stylebox("grabber_highlight", "VScrollBar", scrollbar_grabber_style(COLOR_ACCENT_TEAL))
	theme.set_stylebox("grabber_pressed", "VScrollBar", scrollbar_grabber_style(COLOR_ACCENT_TEAL_BRIGHT))
	return theme


static func make_font() -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(FONT_NAMES)
	font.allow_system_fallback = true
	return font


static func panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = COLOR_PANEL
	style.border_color = COLOR_PANEL_BORDER
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	style.shadow_size = 18
	style.set_content_margin_all(0.0)
	return style


static func button_style(background: Color, border: Color, border_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(5)
	style.content_margin_left = 22.0
	style.content_margin_right = 22.0
	style.content_margin_top = 12.0
	style.content_margin_bottom = 12.0
	return style


## Invisible fill with a bright outline: keyboard focus indicator.
static func focus_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	style.border_color = COLOR_ACCENT_TEAL
	style.set_border_width_all(2)
	style.set_corner_radius_all(5)
	style.set_expand_margin_all(3.0)
	style.draw_center = false
	return style


static func tooltip_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.039, 0.067, 0.118, 0.97)
	style.border_color = COLOR_BUTTON_BORDER
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	return style


static func slider_track_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.059, 0.102, 0.176, 1.0)
	style.border_color = Color(0.16, 0.24, 0.36, 0.9)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_top = 5.0
	style.content_margin_bottom = 5.0
	return style


static func slider_fill_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = COLOR_ACCENT_TEAL.darkened(0.15)
	style.set_corner_radius_all(4)
	style.content_margin_top = 5.0
	style.content_margin_bottom = 5.0
	return style


static func scrollbar_track_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.039, 0.067, 0.118, 0.6)
	style.set_corner_radius_all(3)
	style.content_margin_left = 4.0
	style.content_margin_right = 4.0
	return style


static func scrollbar_grabber_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(3)
	style.content_margin_left = 4.0
	style.content_margin_right = 4.0
	return style


## Simple diamond-shaped slider knob drawn procedurally (no image assets).
static func make_grabber_icon(color: Color, size: int) -> ImageTexture:
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.0, 0.0, 0.0, 0.0))
	var center: float = float(size - 1) * 0.5
	for y in range(size):
		for x in range(size):
			var distance: float = absf(float(x) - center) + absf(float(y) - center)
			if distance <= center:
				var edge: bool = distance > center - 2.0
				image.set_pixel(x, y, Color(0.03, 0.06, 0.1, 1.0) if edge else color)
	return ImageTexture.create_from_image(image)
