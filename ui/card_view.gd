# One card on screen: its picture when available, otherwise a drawn stand-in with the name,
# cost, type, rules text and power/toughness. Optional count badge and dimming.
extends Control

signal clicked(view, button: int)
signal hovered(view)
signal unhovered(view)

const COLORS := {"W": Color("e9e2c8"), "U": Color("5b8fc7"), "B": Color("4a4048"), "R": Color("c4573f"),
	"G": Color("4f8f58"), "M": Color("c9a84a"), "C": Color("9aa1a8"), "L": Color("8a6f52")}
const PIP := {"W": Color("f8f2d8"), "U": Color("4f9be0"), "B": Color("3a3438"), "R": Color("e0533a"), "G": Color("3f9a52")}

var card = {}          # card data (name, cost, type, text, power, toughness, colors)
var printing = {}      # {set, number, rarity} or {}
var count = -1         # badge; -1 hides it
var corner_text = ""     # small label top-left (a price)
var dim = false
var selected = false
var images              # ui/images.gd
var _tex: Texture2D
var _key = ""
var _check = 0.0
var _size = "normal"    # picture size asked of Scryfall: normal / large / png
static var quality = "normal"      # Options → Card picture quality (used for cards 180 px wide and up)
static var foil_on = true          # off on the Low effects setting


func setup(c: Dictionary, pr: Dictionary, imgs, size_px: Vector2 = Vector2(146, 204)) -> void:
	card = c
	printing = pr
	images = imgs
	custom_minimum_size = size_px
	size = size_px
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	mouse_filter = Control.MOUSE_FILTER_STOP
	tooltip_text = ""
	if not pr.is_empty() and images:
		_size = quality if size_px.x >= 180 else "normal"
		_key = "%s:%s:%s" % [pr.set, pr.number, _size]
		images.loaded.connect(_on_loaded)
	if pr.get("foil", false) and foil_on:
		var m = ShaderMaterial.new()
		m.shader = _foil_shader()
		material = m
		tooltip_text = "Foil"
	queue_redraw()


static var _foil: Shader
static func _foil_shader() -> Shader:
	if _foil == null:
		_foil = Shader.new()
		_foil.code = """
shader_type canvas_item;
void fragment() {
	vec4 c = texture(TEXTURE, UV) * COLOR;
	float t = TIME * 0.35;
	float band = SCREEN_UV.x * 1.1 + SCREEN_UV.y * 0.7 - mod(t, 2.4) + 0.2;
	vec3 rainbow = 0.5 + 0.5 * cos(6.2831 * (SCREEN_UV.x * 1.4 - SCREEN_UV.y * 0.8 + t * 0.6 + vec3(0.0, 0.33, 0.67)));
	float glint = exp(-pow(band * 6.0, 2.0));
	c.rgb = mix(c.rgb, c.rgb * (0.85 + 0.35 * rainbow), 0.35) + glint * 0.25;
	COLOR = c;
}
"""
	return _foil


func _on_loaded(key: String, tex: Texture2D) -> void:
	if key == _key or (_tex == null and key == "%s:%s:normal" % [printing.get("set", ""), printing.get("number", "")]):
		_tex = tex
		queue_redraw()


func _process(delta: float) -> void:
	if _tex != null or _key == "" or not is_visible_in_tree():
		return
	_check -= delta
	if _check > 0:
		return
	_check = 0.3
	if get_viewport_rect().intersects(get_global_rect()):
		var t = images.get_tex(printing.set, printing.number, card.name, _size)
		if t == null and _size != "normal":
			# the sharper scan is on its way: show the standard one meanwhile
			var t2 = images.peek(printing.set, printing.number, card.name, "normal")
			if t2 != null:
				_tex = t2
				queue_redraw()
			return
		_tex = t
		if _tex:
			queue_redraw()


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed:
		clicked.emit(self, e.button_index)
		accept_event()


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER:
		hovered.emit(self)
	elif what == NOTIFICATION_MOUSE_EXIT:
		unhovered.emit(self)


func frame_color() -> Color:
	var cols: Array = card.get("colors", [])
	if String(card.get("type", "")).contains("Land"):
		return COLORS.L
	if cols.size() > 1:
		return COLORS.M
	if cols.size() == 1:
		return COLORS[cols[0]]
	return COLORS.C


func _draw() -> void:
	var r = Rect2(Vector2.ZERO, size)
	var radius = size.x * 0.045
	if _tex:
		# Always draw the picture at its own proportions (fit and centre), never stretched.
		var ts = _tex.get_size()
		var k = min(size.x / ts.x, size.y / ts.y)
		var dr = Rect2((size - ts * k) / 2.0, ts * k)
		draw_texture_rect(_tex, dr, false)
		r = dr
	else:
		_draw_standin(r, radius)
	if dim:
		draw_rect(r, Color(0, 0, 0, 0.55))
	if selected:
		draw_rect(r.grow(-1), Color("f2c14e"), false, 3.0)
	if corner_text != "":
		var f2 = get_theme_default_font()
		var fs2 = int(size.x * 0.1)
		var w2 = f2.get_string_size(corner_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x + 12
		var r2 = Rect2(4, 4, w2, fs2 + 8)
		draw_style_box(_box(Color(0.1, 0.25, 0.12, 0.92), 6), r2)
		draw_string(f2, r2.position + Vector2(6, fs2 + 1), corner_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, Color("d8f5d0"))
	if count >= 0:
		var t = "×%d" % count
		var f = get_theme_default_font()
		var fs = int(size.x * 0.11)
		var w = f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 12
		var br = Rect2(size.x - w - 4, size.y - fs - 14, w, fs + 8)
		draw_style_box(_box(Color(0.05, 0.06, 0.08, 0.9), 6), br)
		draw_string(f, br.position + Vector2(6, fs + 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE if count > 0 else Color(1, 0.5, 0.5))


static func _box(c: Color, rad: int) -> StyleBoxFlat:
	var sb = StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(rad)
	return sb


func _draw_standin(r: Rect2, radius: float) -> void:
	var fc = frame_color()
	var dark = fc.lightened(0.0) if fc.get_luminance() > 0.5 else fc
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color("16181c")
	sb.set_corner_radius_all(int(radius * 1.6))
	draw_style_box(sb, r)
	var inner = r.grow(-size.x * 0.045)
	var ib = StyleBoxFlat.new()
	ib.bg_color = fc
	ib.set_corner_radius_all(int(radius))
	draw_style_box(ib, inner)
	var ink = Color("15161a") if fc.get_luminance() > 0.45 else Color("f4f1ea")
	var f = get_theme_default_font()
	var fs = max(9, int(size.x * 0.075))
	var pad = size.x * 0.06
	# name bar
	var bar = Rect2(inner.position + Vector2(pad * 0.4, pad * 0.4), Vector2(inner.size.x - pad * 0.8, fs * 1.7))
	draw_style_box(_box(fc.lightened(0.35), 4), bar)
	var pips = _pips(String(card.get("cost", "")))
	var pip_r = fs * 0.62
	var pips_w = pips.size() * (pip_r * 2 + 1)
	draw_string(f, bar.position + Vector2(5, fs * 1.2), String(card.get("name", "")), HORIZONTAL_ALIGNMENT_LEFT, bar.size.x - pips_w - 10, fs, Color("15161a"))
	var x = bar.end.x - pip_r - 3
	for i in range(pips.size() - 1, -1, -1):
		var p: String = pips[i]
		var c = PIP.get(p, Color("c8c8c8"))
		var ctr = Vector2(x, bar.position.y + bar.size.y / 2)
		draw_circle(ctr, pip_r, c)
		draw_arc(ctr, pip_r, 0, TAU, 16, Color(0, 0, 0, 0.5), 1.0)
		if not PIP.has(p):
			draw_string(f, ctr + Vector2(-pip_r * 0.55, pip_r * 0.5), p, HORIZONTAL_ALIGNMENT_CENTER, pip_r * 1.1, int(fs * 0.85), Color("15161a"))
		x -= pip_r * 2 + 1
	# art window
	var art = Rect2(bar.position + Vector2(0, bar.size.y + pad * 0.3), Vector2(bar.size.x, inner.size.y * 0.36))
	draw_style_box(_box(fc.darkened(0.35), 3), art)
	var initial = String(card.get("name", "?")).left(1)
	draw_string(f, art.position + Vector2(0, art.size.y * 0.68), initial, HORIZONTAL_ALIGNMENT_CENTER, art.size.x, int(art.size.y * 0.55), Color(1, 1, 1, 0.16))
	# type line
	var tl = Rect2(art.position + Vector2(0, art.size.y + pad * 0.3), Vector2(bar.size.x, fs * 1.5))
	draw_style_box(_box(fc.lightened(0.35), 4), tl)
	var rar = String(printing.get("rarity", ""))
	draw_string(f, tl.position + Vector2(5, fs * 1.05), String(card.get("type", "")), HORIZONTAL_ALIGNMENT_LEFT, tl.size.x - 22, int(fs * 0.85), Color("15161a"))
	if rar != "":
		var rc = {"common": Color("222"), "uncommon": Color("9aa7b4"), "rare": Color("d6b25e"), "basic": Color("666")}.get(rar, Color("c070c0"))
		draw_circle(Vector2(tl.end.x - 9, tl.position.y + tl.size.y / 2), fs * 0.38, rc)
	# rules text
	var tb = Rect2(tl.position + Vector2(0, tl.size.y + pad * 0.3), Vector2(bar.size.x, inner.end.y - tl.end.y - pad * 0.9))
	draw_style_box(_box(Color("efe9dc"), 3), tb)
	var text = String(card.get("text", "")).replace("\n", "  ")
	var tfs = max(7, int(fs * 0.72))
	draw_multiline_string(f, tb.position + Vector2(4, tfs + 2), text, HORIZONTAL_ALIGNMENT_LEFT, tb.size.x - 8, tfs, int((tb.size.y - 4) / (tfs * 1.15)), Color("1d1d1d"))
	var pw = String(card.get("power", ""))
	if pw != "":
		var pt = "%s/%s" % [pw, card.get("toughness", "")]
		var pr = Rect2(tb.end - Vector2(fs * 2.8, fs * 1.4), Vector2(fs * 2.8, fs * 1.5))
		draw_style_box(_box(fc.lightened(0.3), 4), pr)
		draw_string(f, pr.position + Vector2(0, fs * 1.1), pt, HORIZONTAL_ALIGNMENT_CENTER, pr.size.x, fs, Color("15161a"))


static func _pips(cost: String) -> Array:
	var out = []
	var re = RegEx.create_from_string("\\{([^}]+)\\}")
	for m in re.search_all(cost):
		out.append(m.get_string(1))
	return out
