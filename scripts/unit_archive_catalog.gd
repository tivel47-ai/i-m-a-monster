extends RefCounted

const MISSIONS = preload("res://scripts/mission_catalog.gd")
const BALANCE = preload("res://scripts/mission_one_unit_balance.gd")
const PROGRESSION = preload("res://scripts/zombie_progression.gd")
const BUILD = preload("res://scripts/zombie_mission_build.gd")

const ART := "res://assets/ui/archive/"
const SPRITES := "res://assets/sprites/characters/"
const ENTRIES := {
	"zombie": {
		"about": "Медлительный боец ближнего боя. Может заразить жителя ударом. Опасен в составе орды.",
		"atlas": "ordinary_zombie/plain-turn.png", "region": Rect2(384, 16, 41, 105),
		"skins": [
			{"art": "zombie-plain"},
			{"art": "zombie-necrosis"},
			{"art": "zombie-wounded"},
			{"art": "zombie-bloom"},
		],
	},
	PROGRESSION.BRUTE: {
		"about": "Самая живучая форма зомби. Медленно сближается с противником и особенно опасна в ближнем бою.",
		"abilities": [
			{"title": "Удар по площади", "description": "Отталкивает основную цель и наносит меньший урон соседним противникам."},
		],
		"atlas": "brute/south_east.png", "region": Rect2(448, 18, 65, 122),
		"skins": [{"art": "brute", "ground_x": 0.46}],
	},
	PROGRESSION.HOUND: {
		"about": "Быстрая форма зомби для преследования. Уязвим в прямом бою.",
		"abilities": [
			{"title": "Прыжок", "description": "На открытом пути прыгает к цели и бьёт её, если приземляется в пределах удара."},
		],
		"atlas": "runner/south.png", "region": Rect2(298, 13, 44, 83),
		"skins": [{"art": "runner", "ground_x": 0.41}],
	},
	PROGRESSION.CARRIER: {
		"about": "Медленная форма зомби. Чаще заражает жителей при попадании в ближнем бою.",
		"atlas": "carrier/south.png", "region": Rect2(292, 18, 55, 82),
		"skins": [{"art": "carrier"}],
	},
	"peasant": {
		"about": "Житель деревни. Работает в поле и по хозяйству. При опасности ищет укрытие.",
		"atlas": "peasant/frames.png", "region": Rect2(381, 11, 39, 109),
		"skins": [
			{"art": "peasant", "title": "Коричневая туника"},
			{"art": "peasant-olive", "title": "Оливковая туника"},
			{"art": "peasant-flax", "title": "Льняной платок"},
		],
	},
	"artisan": {
		"about": "Работает в деревенской мастерской. При нападении может дать отпор.",
		"atlas": "artisan/frames.png", "region": Rect2(377, 12, 46, 108),
		"skins": [{"art": "artisan"}],
	},
	"guard": {
		"about": "Патрулирует деревню, защищает жителей и держит строй при обороне.",
		"atlas": "guards/shield.png", "region": Rect2(159, 190, 61, 110),
		"skins": [
			{"art": "guard-shield", "variant": BALANCE.SHIELD, "title": "Мечник со щитом"},
			{"art": "guard-sword", "variant": BALANCE.SWORD, "title": "Мечник"},
			{"art": "guard-spear", "variant": BALANCE.SPEAR, "title": "Копейщик"},
			{"art": "guard-crossbow", "variant": BALANCE.CROSSBOW, "title": "Арбалетчик"},
		],
	},
	"priest": {
		"about": "Поддерживает стойкость жителей. При тревоге собирает их у церкви или на площади.",
		"abilities": [
			{"title": "Обнаружение скверны", "description": "Разоблачает тайно заражённого жителя после двух секунд непрерывного наблюдения."},
			{"title": "Maledictum", "description": "Освящает разоблачённого жителя и навсегда блокирует его обращение."},
		],
		"atlas": "priest/frames.png", "region": Rect2(457, 18, 44, 109),
		"skins": [{"art": "priest"}],
	},
	"priest_guard": {
		"about": "Сопровождает священника по деревне. При обороне может занять пост у дверей церкви.",
		"atlas": "priest_escort/frames.png", "region": Rect2(457, 19, 47, 108),
		"skins": [{"art": "priest-escort"}],
	},
}
const ZOMBIE_UNIT_PASSIVES := [PROGRESSION.FLESH, PROGRESSION.TENDONS, PROGRESSION.SALIVA, PROGRESSION.GROWTHS,
	PROGRESSION.MUSCLES, PROGRESSION.TISSUES, PROGRESSION.REGENERATION]


static func unlocked(race: String, type_id: String, profile: Dictionary) -> bool:
	match race:
		"human": return type_id in profile.archive_humans
		"zombie": return type_id == "zombie" or PROGRESSION.level(profile, type_id) > 0
	return false


static func stats(race: String, type_id: String, skin: Dictionary, build: Dictionary) -> Array:
	if race == "zombie":
		var form := "" if type_id == "zombie" else type_id
		var base: Dictionary = BALANCE.ZOMBIES[form]
		var bonus := BUILD.passive_bonuses(build, form)
		return [
			["Здоровье", base.health, base.health * (1.0 + bonus.health)],
			["Скорость", base.speed, base.speed * (1.0 + bonus.speed)],
			["Урон за удар", base.damage, base.damage * (1.0 + bonus.damage)],
			["Интервал атак", base.interval, base.interval, " с"],
			["Шанс заражения", base.infection * 100.0, (base.infection + bonus.infection) * 100.0, "%"],
		]
	var base: Dictionary = BALANCE.GUARD_VARIANTS[skin.variant] if type_id == "guard" else BALANCE.HUMANS[type_id]
	var rows := [
		["Здоровье", base.health, base.health],
		["Скорость ходьбы", base.peaceful, base.peaceful],
		["Урон за удар", base.damage, base.damage],
		["Интервал атак", base.interval, base.interval, " с"] if base.interval > 0.0 else ["Интервал атак", null, null],
	]
	if base.has("fleeing"):
		var fleeing: float = base.fleeing * BALANCE.RUN_SPEED_FACTOR
		rows.append(["Скорость бегства", fleeing, fleeing])
	else:
		var tactical: float = base.tactical * BALANCE.COMBAT_SPEED_FACTOR
		rows.append(["Скорость при тревоге", tactical, tactical])
	if base.has("ranged_damage"):
		rows.append(["Урон выстрела", base.ranged_damage, base.ranged_damage])
		rows.append(["Перезарядка", base.ranged_interval, base.ranged_interval, " с"])
		rows.append(["Дальность выстрела", base.ranged_distance, base.ranged_distance])
	return rows


static func learned_upgrades(race: String, type_id: String, build: Dictionary) -> Array[String]:
	var learned: Array[String] = []
	if race == "zombie":
		for id in ZOMBIE_UNIT_PASSIVES:
			if PROGRESSION.level(build, id) > 0 and not (id == PROGRESSION.SALIVA and type_id == PROGRESSION.BRUTE):
				learned.append(id)
	return learned
