class_name ServiceBook
extends RefCounted
## «Книга службы»: послужной список заставы между кампаниями.
## Хранит лучший результат, суммарную статистику и полученные медали в user://service_book.cfg.
## В отладочных прогонах (--uitest / --autoshot) файл не изменяется (enabled = false).

const PATH := "user://service_book.cfg"

static var enabled: bool = true
static var campaigns: int = 0
static var best_rating: float = -1.0
static var total_detained: int = 0
static var total_escaped: int = 0
static var total_contraband: int = 0
static var total_armed: int = 0
static var total_cars: int = 0
static var medals: Array = []
static var last_difficulty: String = "normal"
static var last_chronicle: Array = []
static var _loaded: bool = false


static func load_book() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	campaigns = int(cf.get_value("career", "campaigns", 0))
	best_rating = float(cf.get_value("career", "best_rating", -1.0))
	total_detained = int(cf.get_value("career", "total_detained", 0))
	total_escaped = int(cf.get_value("career", "total_escaped", 0))
	total_contraband = int(cf.get_value("career", "total_contraband", 0))
	total_armed = int(cf.get_value("career", "total_armed", 0))
	total_cars = int(cf.get_value("career", "total_cars", 0))
	medals = []
	var raw = cf.get_value("career", "medals", [])
	if raw is Array:
		for m in raw:
			medals.append(str(m))
	var d: String = str(cf.get_value("prefs", "difficulty", "normal"))
	if GameData.DIFFICULTIES.has(d):
		last_difficulty = d
	last_chronicle = []
	var cr = cf.get_value("career", "last_chronicle", [])
	if cr is Array:
		for line in cr:
			last_chronicle.append(str(line))


static func save_book() -> void:
	if not enabled:
		return
	var cf := ConfigFile.new()
	cf.set_value("career", "campaigns", campaigns)
	cf.set_value("career", "best_rating", best_rating)
	cf.set_value("career", "total_detained", total_detained)
	cf.set_value("career", "total_escaped", total_escaped)
	cf.set_value("career", "total_contraband", total_contraband)
	cf.set_value("career", "total_armed", total_armed)
	cf.set_value("career", "total_cars", total_cars)
	cf.set_value("career", "medals", medals)
	cf.set_value("career", "last_chronicle", last_chronicle)
	cf.set_value("prefs", "difficulty", last_difficulty)
	cf.save(PATH)


static func has_medal(id: String) -> bool:
	load_book()
	return medals.has(id)


static func medal_info(id: String) -> Dictionary:
	for m in GameData.MEDALS:
		if str(m.id) == id:
			return m
	return {}


static func word_for_rating(r: float) -> String:
	if r < 0.0:
		return "—"
	return Ui.rating_word(r)


## Завершает кампанию: обновляет карьеру и возвращает список НОВЫХ медалей.
static func finish_campaign(state: GameState) -> Array:
	load_book()
	var fresh: Array = []
	for id in state.campaign_medals():
		if not medals.has(id):
			medals.append(id)
			fresh.append(id)
	campaigns += 1
	if campaigns >= 3 and not medals.has("veteran"):
		medals.append("veteran")
		fresh.append("veteran")
	best_rating = maxf(best_rating, state.rating)
	total_detained += int(state.stats.get("detained", 0))
	total_escaped += int(state.stats.get("escaped", 0))
	total_contraband += int(state.stats.get("contraband_rub", 0))
	total_armed += int(state.stats.get("armed", 0))
	total_cars += int(state.stats.get("cars", 0))
	last_chronicle = state.chronicle.duplicate()
	save_book()
	return fresh


static func medal_count() -> int:
	load_book()
	return medals.size()
