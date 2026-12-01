# Small helpers for building the screens in code, plus the app's look.
extends RefCounted

const BG := Color("101318")
const PANEL := Color("181c23")
const PANEL2 := Color("212631")
const LINE := Color("2c3340")
const TEXT := Color("e8e4da")
const DIM := Color("9097a3")
const GOLD := Color("e0b85a")
const GOOD := Color("7cc48a")
const BAD := Color("e07a6a")
const RARITY := {"common": Color("c8c8c8"), "uncommon": Color("a9c2d8"), "rare": Color("e0b85a"), "basic": Color("8b8b8b"), "special": Color("c58bd6")}


static func theme() -> Theme:
	var t = Theme.new()
	t.default_font_size = 15
	var flat = func(c: Color, rad: int = 6, pad: int = 8) -> StyleBoxFlat:
		var sb = StyleBoxFlat.new()
		sb.bg_color = c
		sb.set_corner_radius_all(rad)
		sb.content_margin_left = pad
		sb.content_margin_right = pad
		sb.content_margin_top = pad * 0.6
		sb.content_margin_bottom = pad * 0.6
		return sb
	t.set_stylebox("normal", "Button", flat.call(PANEL2))
	t.set_stylebox("hover", "Button", flat.call(PANEL2.lightened(0.12)))
	t.set_stylebox("pressed", "Button", flat.call(GOLD.darkened(0.45)))
	t.set_stylebox("disabled", "Button", flat.call(PANEL.darkened(0.2)))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", DIM.darkened(0.3))
	t.set_color("font_color", "Label", TEXT)
	t.set_stylebox("normal", "LineEdit", flat.call(Color("0c0e12"), 6))
	t.set_stylebox("focus", "LineEdit", flat.call(Color("0c0e12"), 6))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_stylebox("panel", "PanelContainer", flat.call(PANEL, 8, 10))
	t.set_stylebox("panel", "PopupMenu", flat.call(PANEL2, 6))
	t.set_stylebox("normal", "OptionButton", flat.call(PANEL2))
	t.set_stylebox("hover", "OptionButton", flat.call(PANEL2.lightened(0.12)))
	t.set_stylebox("pressed", "OptionButton", flat.call(PANEL2))
	t.set_stylebox("focus", "OptionButton", StyleBoxEmpty.new())
	t.set_stylebox("panel", "ItemList", flat.call(Color("0e1115"), 6, 4))
	t.set_stylebox("selected", "ItemList", flat.call(GOLD.darkened(0.55), 4, 2))
	t.set_stylebox("selected_focus", "ItemList", flat.call(GOLD.darkened(0.5), 4, 2))
	t.set_stylebox("focus", "ItemList", StyleBoxEmpty.new())
	t.set_stylebox("hovered", "ItemList", flat.call(PANEL2, 4, 2))
	t.set_color("font_color", "ItemList", TEXT)
	t.set_constant("v_separation", "ItemList", 6)
	t.set_stylebox("panel", "TooltipPanel", flat.call(Color("0b0d10"), 6))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_stylebox("normal", "CheckBox", flat.call(Color(0, 0, 0, 0), 4, 4))
	t.set_stylebox("hover", "CheckBox", flat.call(PANEL2, 4, 4))
	t.set_stylebox("pressed", "CheckBox", flat.call(Color(0, 0, 0, 0), 4, 4))
	t.set_stylebox("hover_pressed", "CheckBox", flat.call(PANEL2, 4, 4))
	t.set_stylebox("focus", "CheckBox", StyleBoxEmpty.new())
	t.set_color("font_color", "CheckBox", TEXT)
	t.set_stylebox("panel", "AcceptDialog", flat.call(PANEL, 8, 12))
	return t


static func label(text: String, size: int = 15, color: Color = TEXT) -> Label:
	var l = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func button(text: String, cb: Callable, tip: String = "") -> Button:
	var b = Button.new()
	b.text = text
	b.tooltip_text = tip
	b.pressed.connect(cb)
	return b


static func hbox(sep: int = 8) -> HBoxContainer:
	var h = HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func vbox(sep: int = 8) -> VBoxContainer:
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func panel(child: Control = null, color: Color = PANEL) -> PanelContainer:
	var p = PanelContainer.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	p.add_theme_stylebox_override("panel", sb)
	if child:
		p.add_child(child)
	return p


static func spacer() -> Control:
	var c = Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


static func expand(c: Control, h: bool = true, v: bool = false) -> Control:
	if h:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if v:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


static func scroll(child: Control) -> ScrollContainer:
	var s = ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(child)
	return s


static func clear(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.queue_free()


static func pct(x: float) -> String:
	return "%d%%" % int(round(x * 100))


static func one_in(p: float) -> String:
	if p <= 0:
		return "never"
	var n = 1.0 / p
	return "1 in %s" % (str(int(round(n))) if n >= 10 else ("%.1f" % n))
