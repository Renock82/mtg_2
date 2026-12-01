# Screenshot helper: godot --path . --script res://tools/shot.gd -- screen=store do=... out=/tmp/x.png
extends SceneTree
func _init():
	var args = {}
	for a in OS.get_cmdline_user_args():
		var i = a.find("=")
		if i > 0: args[a.left(i)] = a.substr(i + 1)
	var app = load("res://main.tscn").instantiate()
	app.data_prefix = "shot_"
	root.add_child(app)
	for i in 4: await process_frame
	app.images.online = false
	if args.has("gfx"):
		preload("res://ui/graphics.gd").use_preset(app, args["gfx"])
		preload("res://ui/graphics.gd").apply(app)
		app.graphics_changed()
	app.show_screen(args.get("screen", "store"))
	for i in 3: await process_frame
	var s = app.screens[app.screen_name]
	if args.has("do") and s.has_method("demo"):
		await s.demo(args["do"])
	if args.has("options"):
		app.open_options()
		if args["options"] != "":
			var tabs = app._options.find_children("*", "TabContainer", true, false)
			if not tabs.is_empty():
				tabs[0].current_tab = int(args["options"])
	for i in int(args.get("frames", "8")): await process_frame
	root.get_texture().get_image().save_png(args.get("out", "/tmp/shot.png"))
	quit()
