# Groups unparsed lines by their opening words, to find the big families worth teaching.
extends SceneTree
const Parser = preload("res://parser/oracle_parser.gd")
func _init():
	var cards: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/cards_early.json"))
	var fam = {}
	var only = {}   # cards blocked by exactly one family
	for c in cards:
		var r = Parser.parse(c)
		if r.complete: continue
		var fams = {}
		for line in r.unparsed:
			var w = line.split(" ")
			var key = " ".join(w.slice(0, 4))
			key = RegEx.create_from_string("\\{[^}]*\\}").sub(key, "{M}", true)
			key = RegEx.create_from_string("\\d+").sub(key, "N", true)
			fams[key] = true
		for k in fams:
			fam[k] = fam.get(k, 0) + 1
		if fams.size() == 1:
			var k = fams.keys()[0]
			only[k] = only.get(k, 0) + 1
	var keys = fam.keys()
	keys.sort_custom(func(a, b): return fam[a] > fam[b])
	print("family (cards blocked / cards blocked only by it)")
	for k in keys.slice(0, 70):
		print("%4d %4d  %s" % [fam[k], only.get(k, 0), k])
	quit()
