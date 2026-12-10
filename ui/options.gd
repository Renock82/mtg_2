# Options: Esc (when nothing else is open) or the Spellbench Desktop logo at top left.
# Graphics (presets Low → Ultra and each setting on its own), Display and Sound.
# Most changes apply at once; switching the rendering engine needs a restart (offered).
extends Control

const Kit = preload("res://ui/kit.gd")
const G = preload("res://ui/graphics.gd")

var app
var _controls = {}        # key -> control
var _preset: OptionButton
var _note: Label
var _info: Label
var _restart: Button
var _filling = false

const API_NAMES := {"opengl": "OpenGL (most compatible)", "vulkan": "Vulkan (anti-aliasing)", "d3d12": "Direct3D 12 (anti-aliasing)"}


func open(application) -> void:
	app = application
	z_as_relative = false
	z_index = 2100
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var panel = PanelContainer.new()
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.065, 0.06, 0.98)
	sb.border_color = Kit.GOLD.darkened(0.3)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(22)
	sb.shadow_color = Color(0, 0, 0, 0.6)
	sb.shadow_size = 18
	panel.add_theme_stylebox_override("panel", sb)
	panel.custom_minimum_size = Vector2(820, 0)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	add_child(panel)
	var col = Kit.vbox(10)
	panel.add_child(col)
	var head = Kit.hbox(10)
	head.add_child(Kit.label("Options", 26, Kit.GOLD))
	head.add_child(Kit.spacer())
	head.add_child(Kit.label("Esc to close", 13, Kit.DIM))
	head.add_child(Kit.button("Close", close))
	col.add_child(head)
	var tabs = TabContainer.new()
	tabs.custom_minimum_size = Vector2(0, 520)
	col.add_child(tabs)
	tabs.add_child(_graphics_tab())
	tabs.add_child(_display_tab())
	tabs.add_child(_sound_tab())
	tabs.add_child(_game_tab())
	var foot = Kit.hbox(10)
	_note = Kit.label("", 13, Kit.DIM)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	Kit.expand(_note)
	foot.add_child(_note)
	_restart = Kit.button("Restart Spellbench Desktop now", _do_restart, "Close and start again with the new rendering engine")
	_restart.visible = false
	foot.add_child(_restart)
	col.add_child(foot)
	_fill()
	await get_tree().process_frame
	panel.reset_size()
	panel.position = (get_viewport_rect().size - panel.size) / 2.0


func close() -> void:
	app.settings.save(app.data_path("settings.cfg"))
	app.close_options()


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		close()
		accept_event()


# ---------------------------------------------------------------- building
func _grid(parent: Control) -> GridContainer:
	var g = GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 16)
	g.add_theme_constant_override("v_separation", 10)
	parent.add_child(g)
	return g


func _row(g: GridContainer, title: String, ctl: Control, help: String) -> void:
	var l = Kit.label(title, 15)
	l.custom_minimum_size.x = 190
	g.add_child(l)
	ctl.custom_minimum_size.x = 260
	ctl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	g.add_child(ctl)
	var h = Kit.label(help, 12, Kit.DIM)
	h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.custom_minimum_size.x = 300
	g.add_child(h)


func _choice(key: String, items: Array, values: Array) -> OptionButton:
	var o = OptionButton.new()
	for it in items:
		o.add_item(it)
	o.set_meta("values", values)
	o.item_selected.connect(func(i): _changed(key, values[i]))
	_controls[key] = o
	return o


func _graphics_tab() -> Control:
	var box = Kit.vbox(12)
	box.name = "Graphics"
	var top = Kit.hbox(10)
	top.add_child(Kit.label("Quality", 17, Kit.GOLD))
	_preset = OptionButton.new()
	for p in ["Low", "Medium", "High", "Ultra", "Custom"]:
		_preset.add_item(p)
	_preset.custom_minimum_size.x = 200
	_preset.item_selected.connect(func(i):
		if i < 4:
			G.use_preset(app, ["low", "medium", "high", "ultra"][i])
			_after_change())
	top.add_child(_preset)
	_info = Kit.label("", 12, Kit.DIM)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	Kit.expand(_info)
	top.add_child(_info)
	box.add_child(top)
	var g = _grid(box)
	_row(g, "Rendering engine", _choice("api", ["OpenGL", "Vulkan", "Direct3D 12"], ["opengl", "vulkan", "d3d12"]),
		"Vulkan and Direct3D 12 allow anti-aliasing. OpenGL works on any graphics card. Takes effect after a restart; if your card can't run Vulkan, Spellbench Desktop falls back to OpenGL by itself.")
	_row(g, "Anti-aliasing (MSAA)", _choice("aa", ["Off", "2×", "4×", "8×"], [0, 2, 4, 8]),
		"Smooths the jagged edges of tilted cards (your hand fan, tapped cards), arrows and lightning.")
	_row(g, "Card picture filtering", _choice("mipmaps", ["Plain", "Smooth (mipmaps)"], [false, true]),
		"Smooth keeps small cards crisp instead of grainy or shimmering.")
	_row(g, "Card picture quality", _choice("cards", ["Standard (488 px)", "High (672 px)", "Highest (745 px, PNG)"], ["normal", "large", "png"]),
		"Sharper scans from Scryfall for big cards and Z zoom. New ones download once and are kept in C:\\MTG\\cache.")
	_row(g, "Effects", _choice("effects", ["Low", "Medium", "High", "Ultra"], [0, 1, 2, 3]),
		"Lightning, sparks and foil shimmer in the pack opening, and the table's lamp-light shading.")
	_row(g, "Vertical sync", _choice("vsync", ["Off", "On", "Adaptive"], [0, 1, 2]),
		"On stops screen tearing. Adaptive only syncs when the frame rate keeps up.")
	_row(g, "Frame rate limit", _choice("fps", ["30", "60", "120", "144", "165", "240", "Unlimited"], [30, 60, 120, 144, 165, 240, 0]),
		"Unlimited with vertical sync on runs at your monitor's refresh rate.")
	_row(g, "Save power when idle", _choice("low_power", ["Off", "On"], [false, true]),
		"Redraws only when something changes. Good on a laptop battery.")
	return box


func _display_tab() -> Control:
	var box = Kit.vbox(12)
	box.name = "Display"
	var g = _grid(box)
	_row(g, "Window", _choice("window", ["Windowed", "Borderless full screen", "Full screen"], ["windowed", "borderless", "fullscreen"]),
		"Borderless switches instantly with Alt-Tab; full screen takes over the display.")
	var sizes = ["1280x720", "1366x768", "1600x900", "1920x1080", "2560x1440", "3840x2160"]
	_row(g, "Window size", _choice("size", sizes.map(func(x): return x.replace("x", " × ")), sizes),
		"For windowed mode; capped to your screen.")
	_row(g, "Interface size", _choice("ui_scale", ["80%", "90%", "100%", "110%", "125%", "150%"], [0.8, 0.9, 1.0, 1.1, 1.25, 1.5]),
		"Makes text, buttons and cards bigger or smaller everywhere.")
	_row(g, "Frame rate counter", _choice("show_fps", ["Off", "On"], [false, true]),
		"Shows frames per second at the top right.")
	return box


func _sound_tab() -> Control:
	var box = Kit.vbox(12)
	box.name = "Sound"
	var g = _grid(box)
	var on = _choice("sound_on", ["Off", "On"], [false, true])
	_row(g, "Sound effects", on, "Tearing packs, dealing, flips, the rare's drumroll and thunder, and the game table.")
	var vol = HSlider.new()
	vol.min_value = 0
	vol.max_value = 100
	vol.step = 5
	vol.value_changed.connect(func(v):
		if _filling:
			return
		app.set_setting("volume", v)
		_apply_volume())
	_controls["volume"] = vol
	_row(g, "Volume", vol, "")
	return box


func _game_tab() -> Control:
	var box = Kit.vbox(12)
	box.name = "Game"
	var g = _grid(box)
	_row(g, "Computer opponent", _choice("opponent", ["Casual", "Strong"], ["casual", "strong"]),
		"Strong thinks ahead: it tries each play, attack and block on a copy of the game and keeps the best (it beats Casual about 7 games in 10). Casual plays by simple rules.")
	_row(g, "Mulligans", _choice("mulligans", ["On", "Off"], [true, false]),
		"Before the first turn, keep your seven or shuffle them away and draw seven again; when you keep, one card per mulligan goes to the bottom of your library (the London mulligan).")
	_row(g, "Banding damage", _choice("split_by_hand", ["I divide it", "Automatic"], [true, false]),
		"When banding lets you divide combat damage, choose how much each creature takes, or let Spellbench divide it so as few of yours die as possible.")
	return box


# ---------------------------------------------------------------- values
func _value(key: String):
	match key:
		"sound_on":
			return app.sfx.enabled
		"volume":
			return float(app.setting("volume", 80))
		"opponent":
			return String(app.setting("opponent", "strong"))
		"mulligans", "split_by_hand":
			return bool(app.setting(key, true))
	return G.get_value(app, key)


func _fill() -> void:
	_filling = true
	for key in _controls:
		var c = _controls[key]
		var v = _value(key)
		if c is OptionButton:
			var vals: Array = c.get_meta("values")
			var i = vals.find(v)
			if i < 0 and (v is float or v is int):
				for j in vals.size():
					if absf(float(vals[j]) - float(v)) < 0.001:
						i = j
			c.select(max(0, i))
		elif c is HSlider:
			c.value = v
	var p = G.matching_preset(app)
	_preset.select(["low", "medium", "high", "ultra", "custom"].find(p))
	_filling = false
	var running = G.running_api()
	var aa_ok = G.aa_supported()
	_controls.aa.disabled = not aa_ok
	_info.text = "Running on %s · %s" % [API_NAMES[running].get_slice(" (", 0), RenderingServer.get_video_adapter_name()]
	var wanted = String(G.get_value(app, "api"))
	_restart.visible = wanted != running
	if wanted != running:
		_note.text = "The %s engine takes effect after a restart." % API_NAMES[wanted].get_slice(" (", 0)
	elif not aa_ok and int(G.get_value(app, "aa")) > 0:
		_note.text = "Anti-aliasing needs the Vulkan or Direct3D 12 engine."
	else:
		_note.text = "Changes apply straight away and are remembered."


func _changed(key: String, v) -> void:
	if _filling:
		return
	match key:
		"sound_on":
			app.sfx.enabled = v
			app.set_setting("sound", v)
			_fill()
			return
		"opponent", "mulligans", "split_by_hand":
			app.set_setting(key, v)
			return
	G.set_value(app, key, v)
	_after_change()


func _after_change() -> void:
	G.set_value(app, "preset", G.matching_preset(app))
	G.apply(app)
	G.write_api(app)
	app.graphics_changed()
	app.settings.save(app.data_path("settings.cfg"))
	_fill()


func _apply_volume() -> void:
	var v = float(app.setting("volume", 80)) / 100.0
	AudioServer.set_bus_volume_db(0, linear_to_db(max(v, 0.0001)))


func _do_restart() -> void:
	app.settings.save(app.data_path("settings.cfg"))
	OS.set_restart_on_exit(true, OS.get_cmdline_args())
	get_tree().quit()
