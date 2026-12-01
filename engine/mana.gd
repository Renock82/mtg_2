# Mana costs: "{2}{W}{W}" -> {generic: 2, W: 2, …}, and paying them from a pool.
extends RefCounted

const COLORS := ["W", "U", "B", "R", "G"]

static var _re: RegEx

static func parse(cost: String) -> Dictionary:
	if _re == null:
		_re = RegEx.create_from_string("\\{([^}]+)\\}")
	var c := {"generic": 0, "W": 0, "U": 0, "B": 0, "R": 0, "G": 0, "C": 0, "X": 0, "other": 0}
	for m in _re.search_all(cost.to_upper()):
		var sym := m.get_string(1)
		if sym.is_valid_int():
			c.generic += int(sym)
		elif sym == "X":
			c.X += 1
		elif c.has(sym):
			c[sym] += 1
		else:
			c.other += 1   # hybrid, phyrexian, snow: not in the early sets
	return c


static func empty_pool() -> Dictionary:
	return {"W": 0, "U": 0, "B": 0, "R": 0, "G": 0, "C": 0}


static func total(c: Dictionary, x: int = 0) -> int:
	var n: int = c.generic + c.C + c.X * x
	for col in COLORS:
		n += c[col]
	return n


static func text(c: Dictionary, x: int = 0) -> String:
	var out := ""
	if c.X > 0:
		out += "{X}".repeat(c.X)
	if c.generic > 0 or (out == "" and total(c) == 0):
		out += "{%d}" % c.generic
	for col in ["C"] + COLORS:
		out += ("{%s}" % col).repeat(c[col])
	return out


# The coloured symbols as a list, e.g. ["W","W"], and the generic amount (X included).
static func needs(c: Dictionary, x: int) -> Dictionary:
	var colored := []
	for col in COLORS + ["C"]:
		for i in c[col]:
			colored.append(col)
	return {"colored": colored, "generic": c.generic + c.X * x}
