# Where mtg_2 keeps the things it shares with mtg_1 and the user's own files (card picture cache,
# set symbols, printed wording, exports, card back, pack photos, table photo): the "MTG folder".
#   - MTG_HOME environment variable, if set;
#   - run from source: the folder holding the project (C:\MTG\mtg_2 -> C:\MTG);
#   - installed on Windows: the folder above the program's own (C:\MTG\mtg_2\mtg_2.exe -> C:\MTG);
#   - installed on Linux: ~/MTG.
extends RefCounted


static func home() -> String:
	var env = OS.get_environment("MTG_HOME").strip_edges()
	if env != "":
		return env
	if not OS.has_feature("template"):
		return ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	if OS.get_name() == "Windows":
		return OS.get_executable_path().get_base_dir().get_base_dir()
	var dir = OS.get_environment("HOME").path_join("MTG")
	DirAccess.make_dir_recursive_absolute(dir)
	return dir
