# The pack opening show. One pack (or starter box) at a time:
#   drop    the sealed pack falls in, foil shimmering        (a starter box lands instead)
#   idle    waits for a click or Space
#   tear    the top strip rips off, the wrapper slides away  (the box lid lifts off)
#   deal    the cards are dealt face down
#   reveal  you turn the cards over one at a time (click or Space): commons, then uncommons
#           (with "Quick" they turn over by themselves)
#   rumble  a rare (or rarer) moves to the centre and charges up: glow, lightning, rumble
#   flourish  it flips with a thunder crack, a flash, lightning bursts, rays and sparks
#   done    "Next pack"
# The table is an old oak table drawn by a shader (no image files).
# Everything is driven by advance(dt), so it can be stepped exactly (tests, screenshots).
extends Control

signal finished(skipped_all: bool)

const G = preload("res://ui/graphics.gd")
const Kit = preload("res://ui/kit.gd")
const CardView = preload("res://ui/card_view.gd")

const SHIMMER := """
shader_type canvas_item;
uniform float t = 0.0;
uniform float strength = 1.0;
void fragment() {
	vec4 c = texture(TEXTURE, UV) * COLOR;
	float band = UV.x * 0.9 + UV.y * 0.55 - mod(t * 0.45, 2.6) + 0.5;
	float g = exp(-pow(band * 7.0, 2.0));
	vec3 rainbow = 0.5 + 0.5 * cos(6.2831 * (UV.y * 1.3 + UV.x * 0.4 + t * 0.15 + vec3(0.0, 0.33, 0.67)));
	c.rgb += (g * 0.42 + rainbow * 0.05) * strength;
	COLOR = c;
}
"""

const WOOD := """
shader_type canvas_item;
uniform vec2 size = vec2(1600.0, 900.0);
uniform bool emblem = true;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}
float fbm(vec2 p) { float v = 0.0; float a = 0.5; for (int i = 0; i < 5; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; } return v; }
void fragment() {
	vec2 px = UV * size;
	float ph = 148.0;
	float row = floor(px.y / ph);
	float y = px.y - row * ph;
	float x = px.x + hash(vec2(row, 3.0)) * 900.0;
	float seg = 720.0 + hash(vec2(row, 7.0)) * 520.0;
	float plank = floor(x / seg);
	float sx = mod(x, seg);
	vec2 q = vec2(sx, y + plank * 37.0 + row * 91.0);
	// grain runs along the plank, wobbling slowly
	float warp = fbm(vec2(q.x * 0.0025, q.y * 0.02 + plank * 3.1)) * 10.0;
	float rings = sin(q.y * 0.22 + warp) * 0.5 + 0.5;
	rings = pow(rings, 2.2);
	float streak = noise(vec2(q.x * 0.015, q.y * 0.9));
	vec3 light = vec3(0.52, 0.34, 0.18);
	vec3 dark = vec3(0.22, 0.12, 0.055);
	vec3 col = mix(light, dark, rings * 0.65 + streak * 0.2);
	col *= 0.82 + 0.3 * hash(vec2(row, plank + 1.0));
	// a knot now and then
	vec2 kc = vec2(seg * hash(vec2(row, plank + 5.0)), ph * (0.3 + 0.4 * hash(vec2(plank, row + 9.0))));
	float kd = length((vec2(sx, y) - kc) * vec2(0.35, 1.0));
	if (hash(vec2(row, plank + 11.0)) > 0.55) {
		col = mix(col, dark * 0.7, smoothstep(14.0, 2.0, kd) * 0.85);
		col *= 1.0 - 0.18 * sin(kd * 0.9) * smoothstep(40.0, 10.0, kd);
	}
	// seams between planks, and worn edges
	float ey = min(y, ph - y);
	col *= mix(0.25, 1.0, smoothstep(0.0, 4.0, ey));
	float ex = min(sx, seg - sx);
	col *= mix(0.3, 1.0, smoothstep(0.0, 3.0, ex));
	col += vec3(0.05, 0.03, 0.01) * smoothstep(6.0, 3.0, ey) * step(2.0, ey);
	// a faint burned-in ring of five mana-coloured studs at the centre of the table
	vec2 cc = px - size * vec2(0.5, 0.54);
	float cr = length(cc);
	if (emblem) {
	col *= 1.0 - 0.22 * smoothstep(6.0, 0.0, abs(cr - 250.0));
	for (int i = 0; i < 5; i++) {
		float a = -1.5708 + float(i) * 1.2566;
		vec2 sp = vec2(cos(a), sin(a)) * 250.0;
		float sd = length(cc - sp);
		vec3 gem = i == 0 ? vec3(0.95, 0.9, 0.7) : (i == 1 ? vec3(0.25, 0.5, 0.95) : (i == 2 ? vec3(0.15, 0.12, 0.14) : (i == 3 ? vec3(0.9, 0.25, 0.15) : vec3(0.2, 0.65, 0.3))));
		col = mix(col, gem * 0.8, smoothstep(13.0, 10.0, sd) * 0.55);
		col += vec3(0.25, 0.2, 0.1) * smoothstep(13.0, 12.0, sd) * smoothstep(10.0, 11.5, sd) * 0.6;
	}
	}
	// warm lamp light from above, darker at the edges
	vec2 v = (UV - vec2(0.5, 0.42)) * vec2(1.0, 1.25);
	col *= clamp(1.25 - dot(v, v) * 2.1, 0.22, 1.2);
	COLOR = vec4(col, 1.0);
}
"""

var app
var packs: Array = []      # [{pack, name, cards, set}]
var idx = 0
var speed = 1.0           # 1 = ceremonial, ~0.35 = quick
var auto_open = false     # tests: tear without waiting for a click
var phase = ""
var t = 0.0
var clock = 0.0

var _stage: Control        # everything that shakes
var _bg: Control
var _fx_back: Control      # rays and glow behind the finale card
var _fx_front: Control     # flash and ring
var _sparks: CPUParticles2D
var _caption: Label
var _sub: Label
var _counter: Label
var _next_btn: Button
var _skip_btn: Button
var _rest_btn: Button
var _hint: Label
var _pack_body: TextureRect
var _pack_strip: TextureRect
var _box: Control
var _lid: Control
var _shader: Shader
var _slots = []           # [{key, pr, rarity, node, back, front, pos, size, shown}]
var _order = []           # reveal order: slot indices (finale last)
var _finale = -1
var _rng = RandomNumberGenerator.new()
var _is_starter = false
var _box_tex: Texture2D
var _box_si = {}
var _pack_h = 0.0
var _roll_len = 3.2
var _finale_odds = ""


func setup(application, opened_packs: Array, set_code: String, spd: float) -> void:
	app = application
	packs = opened_packs
	speed = spd
	_rng.randomize()
	for p in packs:
		p["set"] = set_code
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_shader = Shader.new()
	_shader.code = SHIMMER
	_build()
	_start_pack(0)


func _build() -> void:
	_bg = app.assets.make_table_bg(true)
	add_child(_bg)
	_stage = Control.new()
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage)
	_fx_back = Control.new()
	_fx_back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fx_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_back.draw.connect(_draw_back_fx)
	_stage.add_child(_fx_back)
	_fx_front = Control.new()
	_fx_front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fx_front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_front.draw.connect(_draw_front_fx)
	add_child(_fx_front)
	_sparks = CPUParticles2D.new()
	_sparks.emitting = false
	_sparks.one_shot = true
	_sparks.amount = G.SPARKS[G.effects(app)]
	_sparks.lifetime = 1.6
	_sparks.explosiveness = 0.95
	_sparks.spread = 180.0
	_sparks.direction = Vector2(0, -1)
	_sparks.initial_velocity_min = 220.0
	_sparks.initial_velocity_max = 620.0
	_sparks.gravity = Vector2(0, 520)
	_sparks.damping_min = 20.0
	_sparks.damping_max = 60.0
	_sparks.scale_amount_min = 3.0
	_sparks.scale_amount_max = 7.0
	var grad = Gradient.new()
	grad.set_color(0, Color(1.0, 0.95, 0.7, 1.0))
	grad.set_color(1, Color(1.0, 0.6, 0.15, 0.0))
	_sparks.color_ramp = grad
	add_child(_sparks)
	# captions and buttons
	_caption = Kit.label("", 30, Kit.GOLD)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_caption.offset_top = 18
	_caption.add_theme_color_override("font_outline_color", Color.BLACK)
	_caption.add_theme_constant_override("outline_size", 6)
	add_child(_caption)
	_sub = Kit.label("", 16, Kit.TEXT)
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_sub.offset_top = 62
	add_child(_sub)
	_hint = Kit.label("Click the pack to open it", 18, Kit.DIM)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_hint.offset_top = -46
	_hint.offset_bottom = -16
	_hint.offset_right = -600
	add_child(_hint)
	var bar = Kit.hbox(8)
	bar.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	bar.offset_left = -560
	bar.offset_top = -52
	bar.offset_right = -16
	bar.offset_bottom = -12
	bar.alignment = BoxContainer.ALIGNMENT_END
	add_child(bar)
	_counter = Kit.label("", 14, Kit.DIM)
	bar.add_child(_counter)
	_rest_btn = Kit.button("Turn over the rest", _turn_rest, "Turn over every card except the rare")
	_rest_btn.visible = false
	bar.add_child(_rest_btn)
	_skip_btn = Kit.button("Skip ▶▶", _skip_pack, "Show this pack's cards now")
	bar.add_child(_skip_btn)
	bar.add_child(Kit.button("Open the rest at once", func(): _close(true), "Skip the show for the remaining packs"))
	_next_btn = Kit.button("Next pack ▶", _next)
	_next_btn.visible = false
	bar.add_child(_next_btn)


# ---------------------------------------------------------------- per pack setup
func _start_pack(i: int) -> void:
	idx = i
	for s in _slots:
		s.node.queue_free()
	_slots = []
	if _pack_body:
		_pack_body.queue_free()
		_pack_body = null
	if _pack_strip:
		_pack_strip.queue_free()
		_pack_strip = null
	if _box:
		_box.queue_free()
		_box = null
	_finale = -1
	_next_btn.visible = false
	_skip_btn.visible = true
	_rest_btn.visible = false
	_bolts = []
	_caption.text = ""
	_sub.text = ""
	_hint.text = ""
	_stage.position = Vector2.ZERO
	var p: Dictionary = packs[i]
	_is_starter = p.cards.size() > 20 or String(p.get("kind", "pack")) == "deck"
	_counter.text = "%s %d of %d" % ["Deck" if _is_starter else "Pack", i + 1, packs.size()]
	var si: Dictionary = app.packs.set_info(p.set)
	if _is_starter:
		_make_box(si)
	else:
		_make_pack(si)
	_make_slots(p)
	_plan_reveals()
	# start downloading pictures now so they're ready when the cards turn over
	for s in _slots:
		app.images.get_tex(s.pr.set, s.pr.number, s.pr.name)
	_go("drop")
	if app.sfx:
		app.sfx.play("whoosh", 0.7)


func _go(ph: String) -> void:
	phase = ph
	t = 0.0


func _view_size() -> Vector2:
	return get_viewport_rect().size


func _make_pack(si: Dictionary) -> void:
	var tex: Texture2D = app.assets.pack_photo(si.name, si.code, "booster", _rng)
	var generated = tex == null
	if generated:
		tex = _generated_wrapper(si)
	var vs = _view_size()
	_pack_h = vs.y * 0.7
	var w = _pack_h * tex.get_width() / float(tex.get_height())
	var strip_frac = 0.105
	var body_tex = AtlasTexture.new()
	body_tex.atlas = tex
	body_tex.region = Rect2(0, tex.get_height() * strip_frac, tex.get_width(), tex.get_height() * (1.0 - strip_frac))
	var strip_tex = AtlasTexture.new()
	strip_tex.atlas = tex
	strip_tex.region = Rect2(0, 0, tex.get_width(), tex.get_height() * strip_frac)
	_pack_body = _tex_rect(body_tex, Vector2(w, _pack_h * (1.0 - strip_frac)))
	_pack_strip = _tex_rect(strip_tex, Vector2(w, _pack_h * strip_frac))
	_pack_strip.pivot_offset = Vector2(w * 0.85, _pack_h * strip_frac)
	_stage.add_child(_pack_body)
	_stage.add_child(_pack_strip)
	_pack_body.gui_input.connect(_on_pack_input)
	_pack_strip.gui_input.connect(_on_pack_input)
	if generated:
		# printed on our own wrapper: set name, year and card count
		var n = packs[idx].cards.size()
		var box = Kit.vbox(4)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.position = Vector2(0, _pack_body.size.y * 0.28)
		box.size = Vector2(w, _pack_body.size.y * 0.5)
		for spec in [[si.name, int(w * 0.11), Color.WHITE], ["BOOSTER PACK", int(w * 0.055), Color(1, 1, 1, 0.85)], ["%d cards · %s" % [n, String(si.released).left(4)], int(w * 0.045), Color(1, 1, 1, 0.7)]]:
			var l = Kit.label(spec[0], spec[1], spec[2])
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.custom_minimum_size.x = w
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
			l.add_theme_constant_override("outline_size", 4)
			l.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.add_child(l)
		_pack_body.add_child(box)


func _tex_rect(tex: Texture2D, sz: Vector2) -> TextureRect:
	var r = TextureRect.new()
	r.texture = tex
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.size = sz
	r.custom_minimum_size = sz
	var m = ShaderMaterial.new()
	m.shader = _shader
	r.material = m
	r.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return r


# A foil wrapper drawn by mtg_2 for sets without a photo.
func _generated_wrapper(si: Dictionary) -> Texture2D:
	var w = 420
	var h = 760
	var img = Image.create(w, h, false, Image.FORMAT_RGBA8)
	var base: Color = _tint(si.code)
	for y in h:
		var crimp = y < 64 or y > h - 64
		for x in w:
			var c: Color
			if crimp:
				var ridge = 0.5 + 0.5 * sin(x * 0.55)
				c = Color(0.75, 0.77, 0.8).lerp(Color(0.95, 0.96, 0.98), ridge * 0.8)
				if (y < 64 and y < 6 + 6 * abs(sin(x * 0.2))) or (y > h - 64 and y > h - 6 - 6 * abs(sin(x * 0.2))):
					c.a = 0.0
			else:
				var g = float(y - 64) / (h - 128)
				c = base.lightened(0.25).lerp(base.darkened(0.35), g)
				c = c.lerp(Color.WHITE, 0.07 * sin(x * 0.05 + y * 0.03))
				if x < 10 or x > w - 10:
					c = c.darkened(0.25)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)
const SET_TINT := {"lea": Color("3d4a6b"), "leb": Color("3d4a6b"), "2ed": Color("4a5878"), "3ed": Color("5b4a3a"),
	"arn": Color("8a5a2e"), "atq": Color("7a6a4e"), "leg": Color("5a3a6e"), "drk": Color("3a2e3e"), "fem": Color("7a3a2e"),
	"4ed": Color("4e6a8a"), "ice": Color("6fa8c8"), "chr": Color("6e5a3a"), "hml": Color("4a6e5a"), "all": Color("5a7a9a"),
	"mir": Color("b07a3a"), "vis": Color("8a4a7a"), "5ed": Color("5a6a7e")}


# The set's wrapper colour: a known one for the old sets, otherwise one picked from the set code.
func _tint(code: String) -> Color:
	if SET_TINT.has(code):
		return SET_TINT[code]
	var h = float(hash(code) % 1000) / 1000.0
	return Color.from_hsv(h, 0.45, 0.62)


func _make_box(si: Dictionary) -> void:
	var tex: Texture2D = app.assets.pack_photo(si.name, si.code, "starter", _rng)
	var vs = _view_size()
	_box = Control.new()
	_box.mouse_filter = Control.MOUSE_FILTER_STOP
	_box.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_box.gui_input.connect(_on_pack_input)
	var bh = vs.y * 0.62
	var bw = bh * (tex.get_width() / float(tex.get_height()) if tex else 0.72)
	_box.size = Vector2(bw, bh)
	_box_tex = tex
	_box_si = si
	_box.draw.connect(_draw_box)
	_stage.add_child(_box)
	_lid = Control.new()
	_lid.size = Vector2(bw * 1.04, bh * 0.2)
	_lid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lid.draw.connect(_draw_lid)
	_lid.visible = tex == null
	_stage.add_child(_lid)


func _draw_box() -> void:
	var tex: Texture2D = _box_tex
	var si: Dictionary = _box_si
	var r = Rect2(Vector2.ZERO, _box.size)
	if tex:
		_box.draw_texture_rect(tex, r, false)
		return
	var base: Color = _tint(si.code)
	var sb = StyleBoxFlat.new()
	sb.bg_color = base.darkened(0.15)
	sb.border_color = base.darkened(0.55)
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(6)
	sb.shadow_color = Color(0, 0, 0, 0.6)
	sb.shadow_size = 18
	_box.draw_style_box(sb, r)
	var inner = r.grow(-18)
	var ib = StyleBoxFlat.new()
	ib.bg_color = base.lightened(0.2)
	ib.set_corner_radius_all(4)
	_box.draw_style_box(ib, inner)
	var f = get_theme_default_font()
	_box.draw_string(f, inner.position + Vector2(0, inner.size.y * 0.34), si.name, HORIZONTAL_ALIGNMENT_CENTER, inner.size.x, int(inner.size.x * 0.14), Color("10141c"))
	var pk: Dictionary = packs[idx]
	var label = "STARTER DECK" if String(pk.get("kind", "pack")) != "deck" else String(pk.name).to_upper()
	_box.draw_multiline_string(f, inner.position + Vector2(8, inner.size.y * 0.46), label, HORIZONTAL_ALIGNMENT_CENTER, inner.size.x - 16, int(inner.size.x * 0.075), 3, Color("10141c"))
	_box.draw_string(f, inner.position + Vector2(0, inner.size.y * 0.9), "%d cards · %s" % [pk.cards.size(), String(si.released).left(4)], HORIZONTAL_ALIGNMENT_CENTER, inner.size.x, int(inner.size.x * 0.055), Color("10141c", 0.8))


func _draw_lid() -> void:
	var si: Dictionary = _box_si
	var base: Color = _tint(si.code)
	var sb = StyleBoxFlat.new()
	sb.bg_color = base.darkened(0.3)
	sb.border_color = base.darkened(0.6)
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(6)
	_lid.draw_style_box(sb, Rect2(Vector2.ZERO, _lid.size))
	_lid.draw_string(get_theme_default_font(), Vector2(0, _lid.size.y * 0.62), si.name.to_upper(), HORIZONTAL_ALIGNMENT_CENTER, _lid.size.x, int(_lid.size.y * 0.32), base.lightened(0.5))


func _make_slots(p: Dictionary) -> void:
	var vs = _view_size()
	var n: int = p.cards.size()
	var cols: int
	var rows: int
	if _is_starter:
		cols = 12
		rows = int(ceil(n / 12.0))
	else:
		rows = 1 if n <= 8 else 2
		cols = int(ceil(n / float(rows)))
	var gap = 10.0 if not _is_starter else 6.0
	var area = Vector2(vs.x * 0.94, vs.y - 190)
	var w = min((area.x - gap * (cols - 1)) / cols, ((area.y - gap * (rows - 1)) / rows) * 63.0 / 88.0)
	var sz = Vector2(w, w * 88.0 / 63.0)
	var total_h = rows * sz.y + (rows - 1) * gap
	var top = 100 + (area.y - total_h) / 2.0
	for j in n:
		var key: String = p.cards[j]
		var pr: Dictionary = app.packs.printing(key)
		var r = j / cols
		var c = j % cols
		var in_row = cols if r < rows - 1 else n - cols * (rows - 1)
		var row_w = in_row * sz.x + (in_row - 1) * gap
		var pos = Vector2((vs.x - row_w) / 2.0 + c * (sz.x + gap), top + r * (sz.y + gap))
		var node = Control.new()
		node.size = sz
		node.pivot_offset = sz / 2.0
		node.mouse_filter = Control.MOUSE_FILTER_PASS
		var back = TextureRect.new()
		if app.assets.card_back:
			back.texture = app.assets.card_back
		back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		back.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		back.size = sz
		node.add_child(back)
		if app.assets.card_back == null:
			back.texture = _fallback_back()
		back.mouse_filter = Control.MOUSE_FILTER_STOP
		back.gui_input.connect(_on_pack_input)
		var front: Control = app.card_view(pr.name, pr, sz)
		front.clicked.connect(func(_v, btn): if btn == MOUSE_BUTTON_LEFT: _click())
		front.visible = false
		node.add_child(front)
		node.visible = false
		_stage.add_child(node)
		_slots.append({"key": key, "pr": pr, "rarity": pr.rarity, "node": node, "back": back, "front": front,
			"pos": pos, "size": sz, "shown": false, "odds": 0.0})


var _fb: Texture2D
func _fallback_back() -> Texture2D:
	if _fb == null:
		var img = Image.create(63, 88, false, Image.FORMAT_RGBA8)
		img.fill(Color("2a2340"))
		for y in 88:
			for x in 63:
				if x < 3 or y < 3 or x > 59 or y > 84:
					img.set_pixel(x, y, Color("0d0b14"))
		_fb = ImageTexture.create_from_image(img)
	return _fb




func _open_now() -> void:
	_hint.text = ""
	_go("tear")
	if app.sfx:
		app.sfx.play("tear" if not _is_starter else "whoosh")


func _skip_pack() -> void:
	_bolts = []
	_flips = []
	_queue = []
	if app.sfx:
		app.sfx.stop_all()
	if _pack_body:
		_pack_body.visible = false
	if _pack_strip:
		_pack_strip.visible = false
	if _box:
		_box.visible = false
		_lid.visible = false
	for i in _slots.size():
		var s = _slots[i]
		s.node.visible = true
		s.node.position = s.pos
		s.node.scale = Vector2.ONE
		s.node.rotation = 0
		_show_face(i, true)
	_finish_pack()


func _next() -> void:
	if idx + 1 < packs.size():
		_start_pack(idx + 1)
	else:
		_close(false)


func _close(skipped: bool) -> void:
	if app.sfx:
		app.sfx.stop_all()
	finished.emit(skipped)
	queue_free()


# ---------------------------------------------------------------- the show
func _process(delta: float) -> void:
	advance(min(delta, 0.05))


func advance(dt: float) -> void:
	t += dt
	clock += dt
	var vs = _view_size()
	for n in [_pack_body, _pack_strip]:
		if n and n.material:
			n.material.set_shader_parameter("t", clock)
	match phase:
		"drop":
			var d = 0.9 * speed
			var k = _ease_out_back(clampf(t / d, 0.0, 1.0))
			_place_wrapper(vs, lerpf(-vs.y, 0.0, k), (1.0 - k) * -0.12)
			if t >= d:
				_go("idle")
				_hint.text = "Click the %s to open it  ·  Space" % ("box" if _is_starter else "pack")
		"idle":
			_place_wrapper(vs, sin(clock * 2.0) * 4.0, sin(clock * 1.3) * 0.01)
			if auto_open and t > 0.3:
				_open_now()
		"tear":
			_animate_open(vs)
		"deal":
			_animate_deal(vs)
		"reveal":
			_animate_reveal()
		"rumble":
			_animate_rumble(vs)
		"flourish":
			_animate_flourish(vs)
		"done":
			pass
	_fx_back.queue_redraw()
	_fx_front.queue_redraw()


static func _ease_out_back(x: float) -> float:
	var c1 = 1.70158
	var c3 = c1 + 1.0
	return 1.0 + c3 * pow(x - 1.0, 3) + c1 * pow(x - 1.0, 2)


static func _ease_in_out(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)


func _place_wrapper(vs: Vector2, dy: float, rot: float) -> void:
	if _is_starter:
		var p = Vector2((vs.x - _box.size.x) / 2.0, (vs.y - _box.size.y) / 2.0 + 20 + dy)
		_box.position = p
		_box.rotation = rot
		_lid.position = p + Vector2(-_box.size.x * 0.02, -_lid.size.y * 0.35)
		_lid.rotation = rot
		return
	var w = _pack_body.size.x
	var top = (vs.y - _pack_h) / 2.0 + 20 + dy
	var x = (vs.x - w) / 2.0
	_pack_strip.position = Vector2(x, top)
	_pack_body.position = Vector2(x, top + _pack_strip.size.y)
	_pack_strip.rotation = rot
	_pack_body.rotation = rot


func _animate_open(vs: Vector2) -> void:
	var d = 1.0 * speed
	var k = clampf(t / d, 0.0, 1.0)
	if _is_starter:
		# lid lifts and tumbles away, then the box drops out of view
		var p = _box.position
		_lid.position = Vector2(p.x - _box.size.x * 0.02 + k * 260, p.y - _lid.size.y * 0.35 - k * 420)
		_lid.rotation = k * 0.9
		_lid.modulate.a = 1.0 - k
		if k > 0.45:
			var k2 = (k - 0.45) / 0.55
			_box.position.y += 0.0
			_box.modulate.a = 1.0 - k2
			_box.position = Vector2(p.x, (vs.y - _box.size.y) / 2.0 + 20 + k2 * k2 * vs.y * 0.7)
	else:
		# the strip tears from left to right and flies off
		var tear_k = clampf(k / 0.45, 0.0, 1.0)
		var base = _pack_body.position - Vector2(0, _pack_strip.size.y)
		_pack_strip.position = base + Vector2(tear_k * 140, -tear_k * tear_k * 260)
		_pack_strip.rotation = tear_k * 0.55
		_pack_strip.modulate.a = 1.0 - tear_k
		if k > 0.4:
			var k2 = (k - 0.4) / 0.6
			_pack_body.position.y = (vs.y - _pack_h) / 2.0 + 20 + _pack_strip.size.y + k2 * k2 * vs.y * 0.8
			_pack_body.modulate.a = 1.0 - k2 * 0.8
	if k >= 1.0:
		_go("deal")


func _animate_deal(vs: Vector2) -> void:
	var per = (0.09 if not _is_starter else 0.03) * speed
	var fly = 0.28 * speed
	var from = Vector2(vs.x / 2.0, vs.y + 40)
	var all_done = true
	for j in _slots.size():
		var s = _slots[j]
		var st = j * per
		var k = clampf((t - st) / fly, 0.0, 1.0)
		if t >= st:
			if not s.node.visible:
				s.node.visible = true
				if app.sfx and (not _is_starter or j % 4 == 0):
					app.sfx.play("deal", 0.6)
			var e = _ease_in_out(k)
			s.node.position = (from - s.size / 2.0).lerp(s.pos, e)
			s.node.rotation = (1.0 - e) * (0.4 if j % 2 == 0 else -0.4)
		if k < 1.0:
			all_done = false
	if all_done:
		_go("reveal")
		_caption.text = ""
		_rest_btn.visible = true
		_update_caption("")


func _show_face(i: int, instant: bool) -> void:
	var s = _slots[i]
	s.shown = true
	s.back.visible = false
	s.front.visible = true
	s.node.scale = Vector2.ONE


# One card turning over: lift, flip on its vertical axis, settle.
func _flip(i: int, k: float, lift: float = 0.08) -> void:
	var s = _slots[i]
	var half = k < 0.5
	s.back.visible = half
	s.front.visible = not half
	var sx = abs(cos(k * PI))
	var up = sin(k * PI) * lift
	s.node.scale = Vector2(sx * (1.0 + up), 1.0 + up)


var _glow: GradientTexture2D
func _glow_tex() -> Texture2D:
	if _glow == null:
		var g = Gradient.new()
		g.set_color(0, Color(1, 1, 1, 0.9))
		g.set_color(1, Color(1, 1, 1, 0.0))
		g.add_point(0.45, Color(1, 1, 1, 0.45))
		_glow = GradientTexture2D.new()
		_glow.gradient = g
		_glow.fill = GradientTexture2D.FILL_RADIAL
		_glow.fill_from = Vector2(0.5, 0.5)
		_glow.fill_to = Vector2(0.5, 0.0)
		_glow.width = 256
		_glow.height = 256
	return _glow


# Commons, then uncommons, then rares, each group from most to least likely. If the rarest card
# is a rare (or rarer), it gets the electric finale; otherwise it is simply the last card turned.
func _plan_reveals() -> void:
	var ev: Dictionary = app.packs.expected_per_pack(packs[idx].pack) if String(packs[idx].get("pack", "")) != "" else {}
	var rank = {"basic": 0, "common": 1, "uncommon": 2, "rare": 3, "mythic": 4, "special": 5}
	for s in _slots:
		s.odds = float(ev.get(s.key, 1.0))
		if s.key.contains("#"):
			s.odds *= 0.5            # a foil is a little more special than its plain version
	var order = range(_slots.size())
	order.sort_custom(func(a, b):
		var ra = rank.get(_slots[a].rarity, 1)
		var rb = rank.get(_slots[b].rarity, 1)
		if ra != rb:
			return ra < rb
		return _slots[a].odds > _slots[b].odds)
	_order = order
	# lay the cards out in reveal order, so they turn over left to right, row by row
	var spots = []
	for sl in _slots:
		spots.append(sl.pos)
	for k in order.size():
		_slots[order[k]].pos = spots[k]
	var last = order[-1]
	_finale = last if _slots[last].rarity in ["rare", "mythic", "special"] else -1
	var per = _slots[last].odds
	_finale_odds = "about %s packs" % Kit.one_in(per) if per > 0 else ""
	_queue = []
	var basics = []
	for i in order:
		if i == _finale:
			continue
		if _is_starter and _slots[i].rarity == "basic":
			basics.append(i)
		else:
			_queue.append([i])
	if not basics.is_empty():
		_queue.push_front(basics)      # a starter's basic lands turn over together
	_flips = []
	_roll_len = 3.4 * max(0.5, speed)


var _queue = []        # groups of slots still face down, in order (each click turns one group)
var _flips = []        # [[slot, started_at]] cards turning over right now
var _auto_t = 0.0


# ---------------------------------------------------------------- input
func _on_pack_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		_click()


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		_click()


func _unhandled_key_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed) or e.echo:
		return
	if e.keycode in [KEY_SPACE, KEY_ENTER, KEY_RIGHT, KEY_KP_ENTER]:
		_click()
		get_viewport().set_input_as_handled()
	elif e.keycode == KEY_ESCAPE:
		if app.zoom_open():
			return
		_close(true)
		get_viewport().set_input_as_handled()


# One click (or Space) moves the show on by one step.
func _click() -> void:
	match phase:
		"drop", "idle":
			_open_now()
		"reveal":
			_turn_next()
		"done":
			_next()


func _turn_next() -> void:
	# finish any card still turning, then start the next one
	for f in _flips:
		_show_face(f[0], true)
	_flips = []
	if not _queue.is_empty():
		var group: Array = _queue.pop_front()
		for i in group:
			_flips.append([i, t])
		var s = _slots[group[0]]
		if app.sfx:
			app.sfx.play("chime" if s.rarity in ["uncommon", "rare"] else "flip", 0.45 if s.rarity == "uncommon" else 0.6)
		app.preview(s.pr.name, s.pr)
		_update_caption(s.rarity)
	elif _finale >= 0:
		_go("rumble")
		_begin_rumble()
	else:
		_finish_pack()


# Turn over everything up to the finale (the "Turn over the rest" button).
func _turn_rest() -> void:
	if phase != "reveal":
		return
	for f in _flips:
		_show_face(f[0], true)
	_flips = []
	while not _queue.is_empty():
		for i in _queue.pop_front():
			_show_face(i, true)
	_update_caption("")
	_hint.text = "Click or press Space to reveal your rare" if _finale >= 0 else ""
	if _finale < 0:
		_finish_pack()


func _update_caption(rarity: String) -> void:
	var names = {"basic": "Basic lands", "common": "Commons", "uncommon": "Uncommons", "rare": "Rares", "mythic": "Mythic rares", "special": "Special cards"}
	if rarity != "":
		var total = 0
		var shown = 0
		for i in _order:
			if i != _finale and _slots[i].rarity == rarity:
				total += 1
				if _slots[i].shown or _is_flipping(i):
					shown += 1
		_caption.text = names.get(rarity, rarity.capitalize())
		_caption.add_theme_color_override("font_color", Kit.RARITY.get(rarity, Kit.TEXT))
		_sub.text = "%d of %d" % [shown, total] if rarity != "basic" else ""
	var left = 0
	for g in _queue:
		left += g.size()
	if left > 0:
		_hint.text = "Click or press Space to turn over the next card  ·  %d to go%s" % [left, "" if _finale < 0 else " before the rare"]
	elif _finale >= 0:
		_hint.text = "Click or press Space to reveal your %s…" % ("mythic" if _slots[_finale].rarity == "mythic" else "rare")
	else:
		_hint.text = "Click or press Space to finish"
	_hint.text += "  ·  point at a card and press Z to read it"


func _is_flipping(i: int) -> bool:
	for f in _flips:
		if f[0] == i:
			return true
	return false


func _animate_reveal() -> void:
	var flip_d = 0.38
	var still = []
	for f in _flips:
		var k = clampf((t - f[1]) / flip_d, 0.0, 1.0)
		_flip(f[0], k)
		if k >= 1.0:
			_show_face(f[0], false)
		else:
			still.append(f)
	_flips = still
	# "Quick": the cards turn over by themselves
	if speed < 1.0:
		_auto_t += 1.0 / 60.0
		if _auto_t >= 0.5 * speed / 0.35:
			_auto_t = 0.0
			if not _queue.is_empty() or _flips.is_empty():
				_turn_next()


func _begin_rumble() -> void:
	_caption.text = "And your %s…" % {"rare": "rare", "mythic": "mythic rare", "special": "special card"}.get(_slots[_finale].rarity, "rare")
	_caption.add_theme_color_override("font_color", Kit.GOLD)
	_sub.text = ""
	_hint.text = ""
	_stage.move_child(_slots[_finale].node, _stage.get_child_count() - 1)
	_rest_btn.visible = false
	_bolts = []
	if app.sfx:
		app.sfx.drumroll(_roll_len + 0.3)
		app.sfx.charge(_roll_len + 0.5)


func _finale_target(vs: Vector2) -> Array:
	var s = _slots[_finale]
	var big = min(vs.y * 0.62 / s.size.y, 2.6)
	var center = vs / 2.0 + Vector2(0, 30)
	return [center - s.size / 2.0, big]


func _animate_rumble(vs: Vector2) -> void:
	var s = _slots[_finale]
	var move_d = 0.6 * max(0.6, speed)
	var tg = _finale_target(vs)
	var k = _ease_in_out(clampf(t / move_d, 0.0, 1.0))
	var p = clampf((t - move_d) / _roll_len, 0.0, 1.0)
	var amp = pow(p, 1.6) * 12.0
	var shake = Vector2(_rng.randf_range(-amp, amp), _rng.randf_range(-amp, amp))
	s.node.position = s.pos.lerp(tg[0], k) + shake
	s.node.scale = Vector2.ONE * lerpf(1.0, tg[1], k)
	s.node.rotation = _rng.randf_range(-1, 1) * 0.035 * p
	for j in _slots.size():
		if j != _finale:
			_slots[j].node.modulate = Color(1, 1, 1, lerpf(1.0, 0.3, k))
	_stage.position = Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * max(0.0, p - 0.55) * 12.0
	# lightning crawling over and around the card, more and more of it
	_bolt_clock -= 1.0 / 60.0
	if _bolt_clock <= 0.0 and t > move_d * 0.6:
		_bolt_clock = lerpf(0.16, 0.04, p)
		var c = s.node.position + s.size / 2.0
		var half = s.size * s.node.scale / 2.0
		var n = 1 + int(p * 4.0 * G.BOLTS[G.effects(app)])
		_bolts = []
		for b in n:
			var from = c + Vector2(_rng.randf_range(-1, 1) * half.x, _rng.randf_range(-1, 1) * half.y)
			var ang = _rng.randf() * TAU
			var reach = half.length() * _rng.randf_range(0.6, 1.0 + 0.9 * p)
			_bolts.append(_bolt(from, c + Vector2(cos(ang), sin(ang)) * reach, 0.55 + 0.45 * p))
		if app.sfx and _rng.randf() < 0.25 + 0.5 * p:
			app.sfx.play("zap", 0.25 + 0.5 * p)
	if t >= move_d + _roll_len:
		_stage.position = Vector2.ZERO
		_go("flourish")
		if app.sfx:
			app.sfx.stop_all()
			app.sfx.play("thunder", 1.0)
			app.sfx.play("crash", 0.7)
		var c = tg[0] + s.size / 2.0
		_sparks.position = c
		_sparks.restart()
		_sparks.emitting = true
		# the burst: lightning thrown out to the edges of the screen
		_bolts = []
		var burst = G.BURST[G.effects(app)]
		for b in burst:
			var ang = b * TAU / burst + _rng.randf_range(-0.15, 0.15)
			_bolts.append(_bolt(c, c + Vector2(cos(ang), sin(ang)) * vs.length() * 0.6, 1.0))
		app.preview(s.pr.name, s.pr)


var _bolts = []
var _bolt_clock = 0.0


# A jagged lightning path (midpoint displacement), with a fork or two.
func _bolt(a: Vector2, b: Vector2, strength: float) -> Dictionary:
	var pts = [a, b]
	var disp = a.distance_to(b) * 0.28
	for gen in 5:
		var np = []
		for i in pts.size() - 1:
			var p0: Vector2 = pts[i]
			var p1: Vector2 = pts[i + 1]
			var mid = (p0 + p1) / 2.0
			var nrm = (p1 - p0).orthogonal().normalized()
			np.append(p0)
			np.append(mid + nrm * _rng.randf_range(-disp, disp))
		np.append(pts[-1])
		pts = np
		disp *= 0.52
	var forks = []
	for f in 2:
		var i = _rng.randi_range(4, pts.size() - 6)
		var dir = (pts[i + 3] - pts[i]).rotated(_rng.randf_range(-0.9, 0.9))
		var fp = [pts[i]]
		var cur: Vector2 = pts[i]
		for k in 6:
			cur += dir * 0.5 + Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * dir.length() * 0.35
			fp.append(cur)
		forks.append(PackedVector2Array(fp))
	return {"pts": PackedVector2Array(pts), "forks": forks, "s": strength}


func _animate_flourish(vs: Vector2) -> void:
	var s = _slots[_finale]
	var tg = _finale_target(vs)
	var flip_d = 0.3
	var k = clampf(t / flip_d, 0.0, 1.0)
	s.node.position = tg[0]
	s.node.rotation = 0
	if k < 1.0:
		_flip(_finale, k, 0.0)
		s.node.scale *= tg[1] * (1.0 + 0.2 * sin(k * PI))
	else:
		_show_face(_finale, false)
		var pop = 1.0 + 0.12 * exp(-(t - flip_d) * 5.0) * cos((t - flip_d) * 14.0)
		s.node.scale = Vector2.ONE * tg[1] * pop
	# afterglow: a few lingering arcs around the card
	if t > 0.6 and t < 2.2:
		_bolt_clock -= 1.0 / 60.0
		if _bolt_clock <= 0.0:
			_bolt_clock = 0.12
			var c = tg[0] + s.size / 2.0
			var half = s.size * tg[1] / 2.0
			_bolts = []
			for b in 2:
				var a = _rng.randf() * TAU
				var from = c + Vector2(cos(a) * half.x, sin(a) * half.y)
				_bolts.append(_bolt(from, from + Vector2(cos(a), sin(a)) * _rng.randf_range(60, 160), 0.5 * (1.0 - (t - 0.6) / 1.6)))
	elif t >= 2.2:
		_bolts = []
	if t > flip_d and _caption.text.begins_with("And"):
		_caption.text = s.pr.name
		_sub.text = "%s%s · %s%s" % [s.rarity.capitalize(), " foil" if s.key.contains("#") else "", app.packs.set_info(s.pr.set).name, ("  ·  " + _finale_odds) if _finale_odds != "" else ""]
		_hint.text = "Point at a card and press Z to read it"
	var hold = 3.0
	if t > flip_d + hold:
		var k2 = _ease_in_out(clampf((t - flip_d - hold) / 0.5, 0.0, 1.0))
		s.node.position = tg[0].lerp(s.pos, k2)
		s.node.scale = Vector2.ONE * lerpf(tg[1], 1.0, k2)
		for j in _slots.size():
			_slots[j].node.modulate = Color(1, 1, 1, lerpf(0.3, 1.0, k2)) if j != _finale else Color.WHITE
		if k2 >= 1.0:
			_finish_pack()


func _finish_pack() -> void:
	_go("done")
	_bolts = []
	_skip_btn.visible = false
	_rest_btn.visible = false
	_next_btn.visible = true
	_next_btn.text = ("Next %s ▶" % ("deck" if _is_starter else "pack")) if idx + 1 < packs.size() else "See all cards ▶"
	_hint.text = ("Click or press Space for the next %s" % ("deck" if _is_starter else "pack") if idx + 1 < packs.size() else "Click or press Space to finish") + "  ·  point at a card and press Z to read it"
	for s in _slots:
		s.node.modulate = Color.WHITE


# ---------------------------------------------------------------- light, lightning, sparkle
const ELECTRIC := Color(0.62, 0.85, 1.0)


func _draw_back_fx() -> void:
	if _finale < 0 or not (phase in ["rumble", "flourish"]):
		return
	var vs = _view_size()
	var s = _slots[_finale]
	var c = s.node.position + s.size / 2.0
	var half = s.size * s.node.scale / 2.0
	if phase == "rumble":
		var p = clampf(t / (0.6 + _roll_len), 0.0, 1.0)
		var rad = half * (1.5 + 1.0 * p)
		var pulse = 0.7 + 0.3 * sin(clock * (8.0 + 22.0 * p))
		_fx_back.draw_texture_rect(_glow_tex(), Rect2(c - rad, rad * 2.0), false, Color(ELECTRIC.r, ELECTRIC.g, ELECTRIC.b, p * pulse))
		_fx_back.draw_texture_rect(_glow_tex(), Rect2(c - rad * 0.7, rad * 1.4), false, Color(Kit.GOLD.r, Kit.GOLD.g, Kit.GOLD.b, p * 0.5))
	else:
		var fade = clampf(1.0 - (t - 3.0) / 0.6, 0.0, 1.0) if t > 3.0 else 1.0
		var rays = 18
		var len = vs.length()
		for i in rays:
			var a = clock * 0.35 + i * TAU / rays
			var w = 0.07
			var pts = PackedVector2Array([c, c + Vector2(cos(a - w), sin(a - w)) * len, c + Vector2(cos(a + w), sin(a + w)) * len])
			_fx_back.draw_colored_polygon(pts, Color(Kit.GOLD.r, Kit.GOLD.g, Kit.GOLD.b, 0.08 * fade))
		var rad = half * 2.5
		_fx_back.draw_texture_rect(_glow_tex(), Rect2(c - rad, rad * 2.0), false, Color(Kit.GOLD.r, Kit.GOLD.g, Kit.GOLD.b, fade))
		_fx_back.draw_texture_rect(_glow_tex(), Rect2(c - rad * 0.8, rad * 1.6), false, Color(ELECTRIC.r, ELECTRIC.g, ELECTRIC.b, 0.6 * fade))


func _draw_front_fx() -> void:
	if _finale < 0 or not (phase in ["rumble", "flourish"]):
		return
	var vs = _view_size()
	var s = _slots[_finale]
	var c = s.node.position + s.size / 2.0
	# lightning: a wide soft glow, then the bright core
	var burst_fade = 1.0
	if phase == "flourish" and t < 0.6:
		burst_fade = 1.0 - t / 0.6
	for b in _bolts:
		var a = b.s * burst_fade
		if a <= 0.01:
			continue
		_fx_front.draw_polyline(b.pts, Color(ELECTRIC.r, ELECTRIC.g, ELECTRIC.b, 0.22 * a), 10.0, true)
		_fx_front.draw_polyline(b.pts, Color(ELECTRIC.r, ELECTRIC.g, ELECTRIC.b, 0.6 * a), 4.0, true)
		_fx_front.draw_polyline(b.pts, Color(1, 1, 1, 0.95 * a), 1.6, true)
		for f in b.forks:
			_fx_front.draw_polyline(f, Color(ELECTRIC.r, ELECTRIC.g, ELECTRIC.b, 0.45 * a), 3.0, true)
			_fx_front.draw_polyline(f, Color(1, 1, 1, 0.7 * a), 1.0, true)
	if phase != "flourish":
		return
	# blue-white flash, then a ring of light
	var fa = clampf(1.0 - t / 0.5, 0.0, 1.0)
	if fa > 0.0:
		_fx_front.draw_rect(Rect2(Vector2.ZERO, vs), Color(0.85, 0.93, 1.0, 0.85 * fa * fa))
	var rk = clampf(t / 0.9, 0.0, 1.0)
	if rk < 1.0:
		_fx_front.draw_arc(c, 60.0 + rk * vs.x * 0.45, 0, TAU, 96, Color(ELECTRIC.r, ELECTRIC.g, ELECTRIC.b, 1.0 - rk), 12.0 * (1.0 - rk) + 2.0)
		_fx_front.draw_arc(c, 40.0 + rk * vs.x * 0.3, 0, TAU, 96, Color(Kit.GOLD.r, Kit.GOLD.g, Kit.GOLD.b, (1.0 - rk) * 0.8), 6.0 * (1.0 - rk) + 1.0)
