# One card on the game table: the card (or its back), turned sideways when tapped, with a
# coloured glow for what you can do with it, and badges for damage, power/toughness and counters.
extends Control

signal clicked(tc, button: int)

const Kit = preload("res://ui/kit.gd")

var oid = ""
var card_name = ""
var face_down = false
var highlight = ""        # "", "playable", "target", "selected", "attacker", "blocker", "attacking"
var badge_pt = ""         # "3/3" when it differs from the printed P/T, shown on creatures
var pt_buff = 0           # >0 green, <0 red
var damage = 0
var counters = ""         # "+1/+1 ×2"
var sick = false
var tapped = false
var app
var _view: Control
var _back: TextureRect
var _fx: Control
var _clock = 0.0
var target_pos = Vector2.ZERO
var target_scale = 1.0
var target_rot = 0.0


func setup(application, name: String, sz: Vector2, down: bool) -> void:
	app = application
	card_name = name
	size = sz
	custom_minimum_size = sz
	pivot_offset = sz / 2.0
	mouse_filter = Control.MOUSE_FILTER_STOP
	_set_face(down)
	_fx = Control.new()
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx.size = sz
	_fx.draw.connect(_draw_fx)
	add_child(_fx)


func _set_face(down: bool) -> void:
	face_down = down
	if _view:
		_view.queue_free()
		_view = null
	if _back:
		_back.queue_free()
		_back = null
	if down:
		_back = TextureRect.new()
		_back.texture = app.assets.card_back
		_back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_back.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_back.size = size
		_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_back)
		move_child(_back, 0)
	else:
		_view = app.card_view(card_name, app.printing_for(card_name), size)
		_view.clicked.connect(func(_v, btn): clicked.emit(self, btn))
		add_child(_view)
		move_child(_view, 0)


func set_face_down(down: bool) -> void:
	if down != face_down:
		_set_face(down)


func resize(sz: Vector2) -> void:
	if sz.is_equal_approx(size):
		return
	custom_minimum_size = sz     # lower the minimum first, or the new size is clamped to the old one
	size = sz
	pivot_offset = sz / 2.0
	_fx.size = sz
	_set_face(face_down)
	move_child(_fx, get_child_count() - 1)


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and face_down:
		clicked.emit(self, e.button_index)


func _process(delta: float) -> void:
	_clock += delta
	# glide toward the place the table wants us
	var k = clampf(delta * 14.0, 0.0, 1.0)
	position = position.lerp(target_pos, k)
	scale = scale.lerp(Vector2.ONE * target_scale, k)
	rotation = lerp_angle(rotation, target_rot, k)
	if highlight != "":
		_fx.queue_redraw()


const GLOW := {"playable": Color(0.35, 0.95, 0.45), "target": Color(1.0, 0.85, 0.25), "selected": Color(0.4, 0.8, 1.0),
	"attacker": Color(1.0, 0.45, 0.3), "attacking": Color(1.0, 0.3, 0.2), "blocker": Color(0.4, 0.8, 1.0)}


func _draw_fx() -> void:
	var r = Rect2(Vector2.ZERO, size)
	if highlight != "":
		var c: Color = GLOW.get(highlight, Color.WHITE)
		var pulse = 0.6 + 0.4 * sin(_clock * 5.0)
		for i in 3:
			_fx.draw_rect(r.grow(2 + i * 3), Color(c.r, c.g, c.b, (0.55 - i * 0.17) * pulse), false, 3.0)
	var f = get_theme_default_font()
	var fs = max(11, int(size.x * 0.13))
	if badge_pt != "":
		var w = f.get_string_size(badge_pt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 12
		var br = Rect2(size.x - w - 3, size.y - fs - 12, w, fs + 8)
		var bg = Color(0.1, 0.1, 0.12, 0.92)
		if pt_buff > 0:
			bg = Color(0.1, 0.35, 0.15, 0.95)
		elif pt_buff < 0:
			bg = Color(0.45, 0.1, 0.1, 0.95)
		_fx.draw_style_box(_sb(bg), br)
		_fx.draw_string(f, br.position + Vector2(6, fs + 1), badge_pt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	if damage > 0:
		var t = "−%d" % damage
		var w = f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 10
		var dr = Rect2(3, size.y - fs - 12, w, fs + 8)
		_fx.draw_style_box(_sb(Color(0.75, 0.12, 0.1, 0.95)), dr)
		_fx.draw_string(f, dr.position + Vector2(5, fs + 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	if counters != "":
		var w = f.get_string_size(counters, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 10
		var cr = Rect2((size.x - w) / 2.0, size.y * 0.42, w, fs + 8)
		_fx.draw_style_box(_sb(Color(0.15, 0.3, 0.55, 0.95)), cr)
		_fx.draw_string(f, cr.position + Vector2(5, fs + 1), counters, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	if sick:
		_fx.draw_string(f, Vector2(size.x - fs * 1.6, fs * 1.3), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, int(fs * 1.1), Color(0.8, 0.85, 1.0, 0.85))


static func _sb(c: Color) -> StyleBoxFlat:
	var s = StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(5)
	return s


func refresh_fx() -> void:
	_fx.queue_redraw()
