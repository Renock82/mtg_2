extends SceneTree
const Parser = preload("res://parser/oracle_parser.gd")
func _init():
	var pre = OS.get_cmdline_user_args()[0]
	var n = int(OS.get_cmdline_user_args()[1]) if OS.get_cmdline_user_args().size() > 1 else 7
	var cards: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cards_early.json"))
	var fam = {}
	var ex = {}
	for c in cards:
		var r = Parser.parse(c)
		for line in r.unparsed:
			var l = RegEx.create_from_string("\\{[^}]*\\}").sub(line, "{M}", true)
			l = RegEx.create_from_string("\\d+").sub(l, "N", true)
			if not l.begins_with(pre): continue
			var key = " ".join(l.split(" ").slice(0, n))
			fam[key] = fam.get(key, 0) + 1
			ex[key] = c.name + ": " + line.substr(0, 120)
	var keys = fam.keys()
	keys.sort_custom(func(a, b): return fam[a] > fam[b])
	for k in keys.slice(0, 40):
		print("%3d  %s   | %s" % [fam[k], k, ex[k]])
	quit()
