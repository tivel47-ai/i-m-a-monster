extends RefCounted

const P = preload("res://scripts/zombie_progression.gd")
const INFECTION = preload("res://scripts/zombie_infection.gd")
const BALANCE = preload("res://scripts/mission_one_unit_balance.gd")
const ZOMBIE = preload("res://scripts/zombie.gd")
const CORE_ICON = preload("res://assets/ui/zombie_style/infection_core.png")
const WIDTH_NOTE := "W — ширина тела обычного персонажа."
const TEXT := {
	P.ACCELERATED_INCUBATION: ["Вирус быстрее распространяется по организму заражённого жителя, ускоряя его превращение в зомби.",
		"Сокращает время до обращения после прямого применения «Инфицирования»."],
	P.PRIMARY_FOCUS: ["Инфекция накапливает больше жизнеспособного Вируса, позволяя заразить больше жителей в начале миссии.",
		"Даёт дополнительные заряды «Инфицирования» в начале каждой попытки."],
	P.FLESH: ["Плоть мертвеца грубеет и выдерживает больше ударов.",
		"У всех форм автоматически растёт запас здоровья от базового значения."],
	P.TENDONS: ["Сухожилия стягивают кости, помогая мертвецам настичь беглецов.",
		"Все формы движутся быстрее. Прибавка к базовой скорости складывается с другими эффектами."],
	P.SALIVA: ["Зараза проникает в раны вместе со слюной мертвеца.",
		"Удары обычных зомби, Бегунов и Носителей чаще заражают. Прибавка складывается с «Зовом разложения»."],
	P.GROWTHS: ["Костяные шипы крошат доски и расщепляют запоры.",
		"Все формы автоматически наносят больше урона дверям и баррикадам, даже изнутри здания."],
	P.MUSCLES: ["Мёртвые мышцы наливаются силой. Каждый удар становится тяжелее.",
		"Усиливает все атаки автоматически, включая прыжок Бегуна, удар по площади и штурм преград."],
	P.TISSUES: ["В омертвевшей плоти вязнут стрелы, болты и камни пращи.",
		"Все формы автоматически получают меньше урона от снарядов. Защита складывается с «Мёртвой стойкостью»."],
	P.REGENERATION: ["В тишине гниющая плоть медленно затягивает раны.",
		"Все формы лечатся сами за каждую полную секунду после ожидания. Движение, бой, атака или потеря здоровья сбрасывают отсчёт."],
	P.HUNGER: ["Голод гонит мертвецов за добычей и ускоряет их шаг."],
	P.FORTITUDE: ["Мёртвая плоть твердеет и смягчает удары врагов."],
	P.SPASM: ["Голод сводит ноги судорогой, но заставляет руки бить чаще."],
	P.DECAY: ["Гниль сочится из ран. Каждый удар чаще несёт заразу.",
		"Бонус складывается со слюной и действует даже на Громилу."],
	P.FURY: ["Мертвецы сжигают остатки жизни, чтобы бить сильнее и чаще."],
	P.BRUTE: ["Тяжёлый удар Громилы отбрасывает жертву и задевает других врагов рядом.",
		"Для каждого видимого врага шанс заражения рассчитывается отдельно."],
	P.HOUND: ["Бегун стремительно настигает добычу и бросается на неё с разбега.",
		"На улице прыгает к цели по свободной прямой. При контакте бьёт как обычно."],
	P.CARRIER: ["Носитель медлителен и слаб в бою, зато его удары особенно заразны."],
}


static func core(mission_key := "", initial_charges := INFECTION.INITIAL_CHARGES,
		incubation_seconds := INFECTION.DURATION) -> Dictionary:
	var action := "назначенную клавишу" if mission_key.is_empty() else "клавишу " + mission_key
	return {
		"title": "Инфицирование", "icon": CORE_ICON, "category": "Основная расовая способность", "key": mission_key,
		"description": "Скверна таится в жителе до обращения. При смертельной ране превращение начинается сразу.",
		"usage": "Нажмите кнопку способности или %s. Укажите ЛКМ крестьянина, ремесленника или здание. Внутри заразится один случайный житель из подходящих." % action,
		"stats": [
			_row("До обращения", _seconds(incubation_seconds)),
			_row("Зарядов на старте", str(initial_charges)),
			_row("Расход за заражение", "1 заряд"),
			_row("Убийств за новый заряд", str(INFECTION.KILLS_PER_CHARGE)),
		],
		"note": "Засчитываются жители, убитые вашими зомби без обращения. Запас зарядов не ограничен.",
		"warnings": ["Повторно заразить цель нельзя. Освящение священника останавливает обращение."],
	}


static func mutation(spec: Dictionary, rank: int, material: ShaderMaterial) -> Dictionary:
	var maximum: int = spec.thresholds.size()
	var incubation: bool = spec.effect == "incubation_seconds"
	var label := "До обращения" if incubation else "Зарядов на старте"
	var current := _seconds(spec.values[rank]) if incubation else str(spec.values[rank])
	var upcoming := []
	for index in range(rank, maximum):
		var value := _seconds(spec.values[index + 1]) if incubation else str(spec.values[index + 1])
		upcoming.append({"level": index + 1, "threshold": spec.thresholds[index], "value": value})
	return {
		"title": spec.title, "icon": CORE_ICON, "icon_material": material,
		"category": "Пассивная мутация «Инфицирования»",
		"description": TEXT[spec.id][0], "usage": TEXT[spec.id][1],
		"stats": [_row(label, current, upcoming[0].value if not upcoming.is_empty() else "")],
		"warnings": [], "progress": {"level": rank, "maximum": maximum, "upcoming": upcoming},
	}


static func unit_core(form_name: String, enabled: bool, mature: bool, owned: bool) -> Dictionary:
	var description := "В темноте под корой дремлет зараза."
	var usage := "Нажмите ЛКМ на очаге, чтобы питать корни Вирусом. Удерживайте ЛКМ для ускорения."
	if mature:
		description = "Мёртвые корни впитали весь Вирус, который могли удержать."
		usage = "Древо созрело и больше не нуждается в подпитке."
	elif not enabled:
		usage = "Корни пока не принимают Вирус." if owned else "Откройте эту форму в основном древе."
	return {"title": form_name, "category": "Развитие юнитов", "description": description,
		"usage": usage, "stats": [], "warnings": []}


static func unit_ability(id: String, form_name: String) -> Dictionary:
	var spec := P.UNITS.definition(id)
	var data: Dictionary = spec.parameters
	var hint := {"warnings": [], "stats": [], "icon": spec.icon,
		"note": "Изучено автоматически в категории «Развитие юнитов»."}
	match id:
		P.UNITS.HUNGRY_GRASP:
			hint.title = "Голодная хватка"
			hint.category = form_name + " · Активная, автоматическая"
			hint.description = "Голодный мертвец вцепляется в добычу."
			hint.usage = "Зомби рвётся к исходной позиции цели. Укусы независимы. Спереди и сбоку шанс равен 100% − 75% × доля оставшегося здоровья. Сзади жертва не может ответить ударом."
			hint.stats = [
				_row("Шанс при подходе", _percent(data.activation_probability, "%", false)),
				_row("Радиус от дальности атаки", _percent(data.range_multiplier, "%", false)),
				_row("От текущей скорости", _percent(data.speed_multiplier, "%", false)),
				_row("Удержание", _seconds(data.grab_seconds)),
				_row("Освобождение", _seconds(data.release_seconds)),
				_row("Попытки укуса", str(data.bite_attempts)),
				_row("Урон от текущей атаки", _percent(data.bite_damage_fraction, "%", false)),
				_row("Шанс заражения", "×" + _number(data.infection_multiplier)),
				_row("Укус сзади в секторе %d°" % data.rear_degrees, _percent(data.rear_probability, "%", false)),
				_row("Перезарядка", "Нет")]
			hint.warnings = [
				"Препятствие срывает рывок. Блок и уклонение действуют против захвата и укусов.",
				"Гибель, обращение, потеря контакта, оглушение или сбивание зомби с ног прерывают обе фазы.",
				"Для повтора цель должна выйти из радиуса и вернуться."]
		P.UNITS.HORDE_FURY:
			hint.title = "Ярость орды"
			hint.category = form_name + " · Условная пассивная"
			hint.description = "Поодиночке они — бездумные мертвецы. Вместе — неумолимая сила, охваченная ненасытной яростью."
			hint.usage = "Каждый живой союзный обычный зомби поблизости усиливает атаку и снижает получаемый боевой урон. Бонус обновляется автоматически. Препятствия не мешают."
			hint.stats = [
				_row("Урон за союзника", _percent(data.outgoing_per_ally)),
				_row("Снижение урона за союзника", _percent(data.reduction_per_ally, " п. п.", false)),
				_row("Максимум урона", _percent(data.maximum_outgoing)),
				_row("Максимум снижения", _percent(data.maximum_reduction, "%", false)),
				_row("Предел союзников", str(data.maximum_allies)),
				_row("Радиус от обзора", _percent(data.vision_fraction, "%", false)),
				_row("Обновление", _seconds(data.interval_seconds)),
				_row("После появления", "Через " + _seconds(data.interval_seconds))]
			hint.warnings = ["Сам зомби и особые формы не учитываются. Прямой расход здоровья не снижается."]
		P.UNITS.DEATH_IS_NOT_THE_END:
			hint.title = "Смерть — не конец"
			hint.category = form_name + " · Пассивная при смерти"
			hint.description = "Даже смерть не способна окончательно остановить некоторых мертвецов."
			hint.usage = "При каждой гибели зомби получает независимый шанс воскреснуть на месте смерти. Пока он встаёт, он остаётся мёртвым. После подъёма возвращается в бой и выполняет последний действующий приказ."
			hint.stats = [
				_row("Шанс воскрешения", _percent(data.probability, "%", false)),
				_row("До начала подъёма", _seconds(data.delay_seconds)),
				_row("Подъём", _seconds(data.rise_seconds)),
				_row("Возвращение в бой", "Через " + _seconds(data.delay_seconds + data.rise_seconds)),
				_row("От максимального здоровья", _percent(data.health_fraction, "%", false)),
				_row("Число воскрешений", "Не ограничено"),
				_row("Перезарядка", "Нет")]
			hint.warnings = ["Враги не могут помешать подъёму. Управление возвращается после его завершения.",
				"Временные эффекты исчезают. Изученные способности и постоянные улучшения сохраняются."]
	return hint


static func _base(id: String) -> Dictionary:
	return {
		"title": P.NODES[id].title, "icon": P.NODES[id].icon, "description": TEXT[id][0],
		"stats": [], "warnings": [],
	}


static func ability(id: String, rank: int, mission_key := "") -> Dictionary:
	var hint := _base(id)
	hint.level = rank
	hint.key = mission_key
	_active(hint, id, rank, mission_key)
	return hint


static func perk(id: String, draft: P.Draft) -> Dictionary:
	var spec: Dictionary = P.NODES[id]
	var rank := P.level(draft.build, id)
	var maximum: int = spec.costs.size()
	var hint := _base(id)
	hint.progress = {
		"level": rank, "maximum": maximum, "balance": draft.build.virus, "currency": "Вирус",
		"requirements": [], "block": draft.purchase_block(id),
	}
	if rank < maximum:
		hint.progress.cost = spec.costs[rank]
		for parent: String in spec.requires:
			hint.progress.requirements.append({
				"title": P.NODES[parent].title, "level": P.level(draft.build, parent),
				"required": spec.requires[parent],
			})
	if id in P.FORMS:
		_form(hint, id, rank)
	elif spec.get("optional", false):
		_active(hint, id, rank)
	else:
		_passive(hint, id, rank)
	return hint


static func _row(label: String, value: String, next := "") -> Dictionary:
	return {"label": label, "value": value, "next": next if next != value else ""}


static func _number(value: float) -> String:
	return ("%.2f" % value).trim_suffix("0").trim_suffix("0").trim_suffix(".").replace(".", ",")


static func _seconds(value: float) -> String:
	return _number(value) + " с"


static func _percent(value: float, suffix := "%", signed := true) -> String:
	return ("+" if signed and value > 0 else "") + _number(value * 100) + suffix


static func _passive(hint: Dictionary, id: String, rank: int) -> void:
	hint.category = "Пассивное улучшение"
	hint.usage = TEXT[id][1]
	var spec: Dictionary = P.NODES[id]
	var label: String
	var step: float
	var suffix := "%"
	var signed := true
	match id:
		P.FLESH:
			label = "Максимум здоровья"
			step = spec.hp_per_level
		P.TENDONS:
			label = "Скорость движения"
			step = spec.speed_per_level
		P.SALIVA:
			label = "Шанс заражения"
			step = spec.infection_per_level
			suffix = " п. п."
			hint.note = "Прибавка в процентных пунктах."
			hint.warnings.append("На Громилу слюна не действует.")
		P.GROWTHS:
			label = "Урон преградам"
			step = spec.entrance_per_level
		P.MUSCLES:
			label = "Урон за удар"
			step = spec.damage_per_level
		P.TISSUES:
			label = "Снижение урона издали"
			step = spec.ranged_reduction_per_level
			signed = false
			hint.warnings.append("В ближнем бою защита не действует.")
		P.REGENERATION:
			label = "Лечение за секунду"
			step = spec.rate_per_level
			signed = false
			hint.stats.append(_row("Неподвижно вне боя", _seconds(spec.delay)))
			hint.note = "Лечение зависит от максимума здоровья."
			hint.warnings.append("Лечение только до %s максимума здоровья." % _percent(spec.cap, "%", false))
	var next := _percent(step * (rank + 1), suffix, signed) if rank < spec.costs.size() else ""
	hint.stats.push_front(_row(label, _percent(step * rank, suffix, signed), next))


static func _active(hint: Dictionary, id: String, rank: int, mission_key := "") -> void:
	hint.category = "Активная способность"
	var binding := "слота" if mission_key.is_empty() else mission_key
	hint.usage = "Нажмите значок или клавишу %s и укажите ЛКМ центр круга. Эффект получают все ваши зомби в круге, даже в зданиях." % binding
	if mission_key.is_empty():
		hint.usage = "Перетащите в слот панели. " + hint.usage
	if TEXT[id].size() > 1:
		hint.usage += " " + TEXT[id][1]
	var spec: Dictionary = P.NODES[id]
	var current: Dictionary = spec.effects[rank - 1] if rank > 0 else {}
	var next: Dictionary = spec.effects[rank] if hint.has("progress") and rank < spec.effects.size() else {}
	var fields := {}
	match id:
		P.HUNGER:
			fields["Скорость движения"] = "speed"
		P.FORTITUDE:
			fields["Снижение входящего урона"] = "reduction"
			hint.warnings.append("Не лечит и не защищает от расхода здоровья при ярости.")
		P.SPASM:
			fields["Частота атак"] = "frequency"
			hint.warnings.append("Скорость движения −%s от базовой." % _percent(-spec.effects[0].speed, "%", false))
		P.DECAY:
			fields["Шанс заражения при ударе"] = "infection"
		P.FURY:
			fields["Урон за удар"] = "bonus"
			fields["Частота атак"] = "bonus"
			hint.warnings.append("Каждый зомби теряет %s максимума здоровья в секунду. Защита не спасает. Возможна гибель!" % _percent(spec.health_per_second, "%", false))
	fields["Длительность"] = "duration"
	fields["Радиус"] = "radius"
	fields["Применений за миссию"] = "uses"
	for label in fields:
		var key: String = fields[label]
		var value := _effect(key, current.get(key, 0))
		var upgrade := _effect(key, next[key]) if not next.is_empty() else ""
		hint.stats.append(_row(label, value, upgrade))
	hint.note = WIDTH_NOTE + " Повторное применение продлевает эффект без усиления. Выход из круга его не снимает."
	if id == P.DECAY:
		hint.note += " Прибавка в процентных пунктах."
	hint.warnings.append("Пустой круг тоже тратит применение.")


static func _effect(key: String, value: float) -> String:
	match key:
		"duration": return _seconds(value)
		"radius": return _number(value) + " W"
		"uses": return _number(value)
		"infection": return _percent(value, " п. п.")
		"reduction": return _percent(value, "%", false)
	return _percent(value)


static func _form(hint: Dictionary, id: String, rank: int) -> void:
	hint.category = "Особая форма"
	hint.usage = "После покупки форма может появиться при любом обращении. Шанс не зависит от других форм."
	if TEXT[id].size() > 1:
		hint.usage += " " + TEXT[id][1]
	var spec: Dictionary = P.NODES[id]
	var base: Dictionary = BALANCE.ZOMBIES[id]
	var chance := _percent(spec.chance, "%", false)
	hint.stats = [
		_row("Шанс при обращении", chance if rank > 0 else "0%", chance),
		_row("Здоровье", _number(base.health)),
		_row("Урон за удар", _number(base.damage)),
		_row("Интервал атак", _seconds(base.interval)),
		_row("Скорость движения", _number(base.speed) + " ед./с"),
		_row("Шанс заражения при ударе", _percent(base.infection, "%", false)),
	]
	hint.note = "Без улучшений. Скорость в единицах мира за секунду."
	if id == P.BRUTE:
		hint.stats.append(_row("Урон соседним целям", _percent(spec.splash, "%", false)))
		hint.stats.append(_row("Радиус удара", _number(spec.radius) + " W"))
		hint.stats.append(_row("Отталкивание цели", "≈ " + _number(spec.knockback) + " W"))
		hint.note += " " + WIDTH_NOTE
		hint.warnings.append("«Заразная слюна» на Громилу не действует.")
	elif id == P.HOUND:
		hint.stats.append(_row("Дистанция прыжка", "свыше %s до %s" % [
			_number(ZOMBIE.INFECTION_DISTANCE), _number(ZOMBIE.POUNCE_RANGE)]))
		hint.stats.append(_row("Повторный прыжок при отходе", "от " + _number(ZOMBIE.POUNCE_REARM_DISTANCE)))
		hint.warnings.append("В зданиях и при штурме Бегун не прыгает.")
