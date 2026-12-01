# Graphics settings: the presets (Low → Ultra), what each setting does, and applying them.
# Stored in settings.cfg, section [graphics]. The rendering engine (OpenGL / Vulkan / Direct3D 12)
# is chosen at start-up, so it's written to override.cfg next to project.godot and needs a restart.
extends RefCounted

const KEYS := ["api", "aa", "mipmaps", "cards", "effects", "vsync", "fps", "low_power"]

# Low: lightest on old laptops. Medium: the look mtg_2 always had. High / Ultra: anti-aliasing
# (needs the Vulkan or Direct3D 12 engine), sharper card scans, more lightning and sparks.
const PRESETS := {
	"low": {"api": "opengl", "aa": 0, "mipmaps": false, "cards": "normal", "effects": 0, "vsync": 1, "fps": 60, "low_power": true},
	"medium": {"api": "opengl", "aa": 0, "mipmaps": true, "cards": "normal", "effects": 1, "vsync": 1, "fps": 60, "low_power": false},
	"high": {"api": "vulkan", "aa": 4, "mipmaps": true, "cards": "large", "effects": 2, "vsync": 1, "fps": 0, "low_power": false},
	"ultra": {"api": "vulkan", "aa": 8, "mipmaps": true, "cards": "png", "effects": 3, "vsync": 1, "fps": 0, "low_power": false},
}
const DEFAULTS := {"preset": "medium", "api": "opengl", "aa": 0, "mipmaps": true, "cards": "normal", "effects": 1,
	"vsync": 1, "fps": 60, "low_power": false, "window": "windowed", "size": "1600x900", "ui_scale": 1.0, "show_fps": false}

# what each effects level changes (see pack_ceremony.gd, card_view.gd, assets.gd)
const BOLTS := [0.35, 0.7, 1.0, 1.45]
const BURST := [5, 9, 14, 22]
const SPARKS := [40, 80, 140, 240]


static func get_value(app, key: String):
	return app.settings.get_value("graphics", key, DEFAULTS[key])


static func set_value(app, key: String, v) -> void:
	app.settings.set_value("graphics", key, v)


# Which preset the current settings match ("custom" when none).
static func matching_preset(app) -> String:
	for p in PRESETS:
		var same = true
		for k in KEYS:
			if get_value(app, k) != PRESETS[p][k]:
				same = false
		if same:
			return p
	return "custom"


static func use_preset(app, p: String) -> void:
	for k in PRESETS[p]:
		set_value(app, k, PRESETS[p][k])
	set_value(app, "preset", p)


static func effects(app) -> int:
	return clampi(int(get_value(app, "effects")), 0, 3)


static func card_size(app) -> String:
	return String(get_value(app, "cards"))


# The engine mtg_2 is running on right now: "opengl", "vulkan" or "d3d12".
static func running_api() -> String:
	if RenderingServer.get_rendering_device() == null:
		return "opengl"            # the Compatibility renderer has no RenderingDevice
	var d = String(ProjectSettings.get_setting("rendering/rendering_device/driver.windows", "vulkan")) if OS.get_name() == "Windows" else "vulkan"
	return "d3d12" if d == "d3d12" else "vulkan"


static func aa_supported() -> bool:
	return running_api() != "opengl"


# Apply everything that can change while running.
static func apply(app) -> void:
	var tree = app.get_tree()
	var vp: Viewport = tree.root
	# anti-aliasing: smooths the edges of tilted cards, arrows and lightning (Vulkan / Direct3D 12 only)
	var aa = int(get_value(app, "aa"))
	if aa_supported():
		vp.msaa_2d = {0: Viewport.MSAA_DISABLED, 2: Viewport.MSAA_2X, 4: Viewport.MSAA_4X, 8: Viewport.MSAA_8X}.get(aa, Viewport.MSAA_DISABLED)
	# mipmaps: card pictures shown small stay smooth instead of grainy
	vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if bool(get_value(app, "mipmaps")) else Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
	# frame rate, vertical sync, power saving
	Engine.max_fps = int(get_value(app, "fps"))
	var vs = int(get_value(app, "vsync"))
	DisplayServer.window_set_vsync_mode([DisplayServer.VSYNC_DISABLED, DisplayServer.VSYNC_ENABLED, DisplayServer.VSYNC_ADAPTIVE][clampi(vs, 0, 2)])
	OS.low_processor_usage_mode = bool(get_value(app, "low_power"))
	# interface size
	vp.content_scale_factor = clampf(float(get_value(app, "ui_scale")), 0.7, 1.6)
	# window
	if DisplayServer.get_name() != "headless":
		var mode = String(get_value(app, "window"))
		var want = {"windowed": DisplayServer.WINDOW_MODE_WINDOWED, "borderless": DisplayServer.WINDOW_MODE_FULLSCREEN, "fullscreen": DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN}.get(mode, DisplayServer.WINDOW_MODE_WINDOWED)
		if DisplayServer.window_get_mode() != want:
			DisplayServer.window_set_mode(want)
		if want == DisplayServer.WINDOW_MODE_WINDOWED:
			var sz = String(get_value(app, "size")).split("x")
			if sz.size() == 2:
				var s = Vector2i(int(sz[0]), int(sz[1]))
				var screen = DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
				s = Vector2i(mini(s.x, screen.size.x), mini(s.y, screen.size.y))
				if DisplayServer.window_get_size() != s:
					DisplayServer.window_set_size(s)
					DisplayServer.window_set_position(screen.position + (screen.size - s) / 2)


# The engine is picked when mtg_2 starts: write it to override.cfg (read by Godot at start-up).
# Returns true when it differs from what's running now (a restart is needed).
static func write_api(app) -> bool:
	var api = String(get_value(app, "api"))
	var path = override_path()
	var cf = ConfigFile.new()
	cf.load(path)
	if api == "opengl":
		cf.set_value("rendering", "renderer/rendering_method", "gl_compatibility")
	else:
		cf.set_value("rendering", "renderer/rendering_method", "forward_plus")
		cf.set_value("rendering", "rendering_device/driver.windows", api)
		cf.set_value("rendering", "rendering_device/fallback_to_opengl3", true)
	cf.save(path)
	return api != running_api()


static func override_path() -> String:
	if OS.has_feature("template"):
		return OS.get_executable_path().get_base_dir().path_join("override.cfg")
	return ProjectSettings.globalize_path("res://override.cfg")
