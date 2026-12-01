# Your own pictures, read from the MTG folder at run time (never bundled with mtg_2):
#   C:\MTG\cardback.png                         the back of every face-down card
#   C:\MTG\packs\<Set name>\*.jpg|png|webp      pack and starter photos (same rules as mtg_1's
#   C:\MTG\packs\<set code>[-starter].jpg        packs\README.txt: "Starter"/"Deck" in the name
#                                               = starter box, "Play" = play booster, else booster)
# Without them, mtg_2 draws its own card back and its own foil wrappers and boxes.
extends Node

var base_dir = ""
var card_back: Texture2D
var _packs = []         # [{path, set_key, kind}]
var _tex = {}


func _ready() -> void:
	base_dir = ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	if OS.has_feature("template"):
		base_dir = OS.get_executable_path().get_base_dir().get_base_dir()
	card_back = _load(base_dir.path_join("cardback.png"))
	if card_back == null:
		card_back = _load(base_dir.path_join("cardback.jpg"))
	_scan_packs()


func _load(p: String) -> Texture2D:
	if _tex.has(p):
		return _tex[p]
	if not FileAccess.file_exists(p):
		return null
	var img = Image.load_from_file(p)
	if img == null or img.is_empty():
		return null
	if p.get_file().begins_with("cardback"):
		preload("res://ui/images.gd").round_corners(img)
	img.generate_mipmaps()
	var t = ImageTexture.create_from_image(img)
	_tex[p] = t
	return t


static func _kind_of(file: String) -> String:
	var f = file.to_lower()
	if f.contains("starter") or f.contains("deck"):
		return "starter"
	if f.contains("play"):
		return "play"
	return "booster"


func _scan_packs() -> void:
	_packs = []
	var root = base_dir.path_join("packs")
	var d = DirAccess.open(root)
	if d == null:
		return
	for f in d.get_files():
		if f.get_extension().to_lower() in ["jpg", "jpeg", "png", "webp"]:
			# loose files: ice.jpg, ice-starter.jpg
			_packs.append({"path": root.path_join(f), "set_key": f.get_basename().get_slice("-", 0).to_lower(), "kind": _kind_of(f)})
	for sub in d.get_directories():
		var sd = DirAccess.open(root.path_join(sub))
		if sd == null:
			continue
		for f in sd.get_files():
			if f.get_extension().to_lower() in ["jpg", "jpeg", "png", "webp"]:
				_packs.append({"path": root.path_join(sub).path_join(f), "set_key": sub.to_lower(), "kind": _kind_of(f)})


# ---------------------------------------------------------------- the table top
# Your table picture: C:\MTG\table.jpg (or .png) if you put one there, otherwise the oak photo
# that comes with mtg_2 (assets/table.jpg); the drawn wood is the last resort.
var _table_tex = null

func table_texture() -> Texture2D:
	if _table_tex == null:
		_table_tex = false
		for p in [base_dir.path_join("table.jpg"), base_dir.path_join("table.png"), ProjectSettings.globalize_path("res://assets/table.jpg"),
				OS.get_executable_path().get_base_dir().path_join("assets/table.jpg")]:
			var t = _load(p)
			if t:
				_table_tex = t
				break
	return _table_tex if _table_tex is Texture2D else null


const VIGNETTE := """
shader_type canvas_item;
uniform float strength = 1.0;
void fragment() {
	vec2 v = (UV - vec2(0.5, 0.45)) * vec2(1.0, 1.3);
	float d = dot(v, v);
	float dark = clamp(d * 1.9 - 0.08, 0.0, 0.78) * strength;
	COLOR = vec4(0.03, 0.015, 0.0, dark);
}
"""

# A full-window table top for the pack show and the game table.
static var vignette_on = true      # off on the Low effects setting


func make_table_bg(emblem: bool = true) -> Control:
	var root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex = table_texture()
	if tex:
		var tr = TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(tr)
		var vg = ColorRect.new()
		vg.visible = vignette_on
		vg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		vg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sh = Shader.new()
		sh.code = VIGNETTE
		var m = ShaderMaterial.new()
		m.shader = sh
		vg.material = m
		root.add_child(vg)
	else:
		var bg = ColorRect.new()
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sh = Shader.new()
		sh.code = preload("res://ui/pack_ceremony.gd").WOOD
		var m = ShaderMaterial.new()
		m.shader = sh
		m.set_shader_parameter("size", get_viewport().get_visible_rect().size)
		m.set_shader_parameter("emblem", emblem)
		bg.material = m
		root.add_child(bg)
	return root


func has_card_back() -> bool:
	return card_back != null


# A photo of this set's product (random when there are several), or null.
func pack_photo(set_name: String, set_code: String, kind: String, rng: RandomNumberGenerator) -> Texture2D:
	var hits = []
	for p in _packs:
		if (p.set_key == set_name.to_lower() or p.set_key == set_code.to_lower()) and p.kind == kind:
			hits.append(p.path)
	if hits.is_empty():
		return null
	return _load(hits[rng.randi_range(0, hits.size() - 1)])
