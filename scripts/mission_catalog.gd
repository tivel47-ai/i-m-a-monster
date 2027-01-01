extends RefCounted

const ZOMBIE_PROGRESSION = preload("res://scripts/zombie_progression.gd")
const ORDINARY_ART = preload("res://assets/sprites/characters/ordinary_zombie/frames.gd")

const HUMAN_TYPES := {
	"peasant": "Крестьянин",
	"artisan": "Ремесленник",
	"guard": "Стражник",
	"priest": "Священник",
	"priest_guard": "Охранник священника",
}
const ZOMBIE_TYPES := {
	"zombie": "Обычный зомби",
	ZOMBIE_PROGRESSION.BRUTE: ZOMBIE_PROGRESSION.NODES[ZOMBIE_PROGRESSION.BRUTE].title,
	ZOMBIE_PROGRESSION.HOUND: ZOMBIE_PROGRESSION.NODES[ZOMBIE_PROGRESSION.HOUND].title,
	ZOMBIE_PROGRESSION.CARRIER: ZOMBIE_PROGRESSION.NODES[ZOMBIE_PROGRESSION.CARRIER].title,
}

# Content lives here; navigation does not depend on individual scene paths.
const MISSIONS := {
	"village": {
		"name": "Тестовая карта",
		"description": "Небольшая деревня с жилыми домами, площадью и хозяйственными постройками.",
		"objectives": "Заразите или уничтожьте не менее 80% жителей деревни.",
		"scene": "res://scenes/test_map.tscn",
		"races": ["zombie"],
	},
	"mission_1": {
		"name": "Миссия №1",
		"description": "Большая деревня с часовней, полями, мастерскими и постом стражи. На востоке — река с деревянным мостом.",
		"objectives": "Заразите или уничтожьте не менее 80% жителей деревни.",
		"scene": "res://scenes/village_simulation_map.tscn",
		"preview": "res://assets/maps/mission_01_preview.png",
		"world_site": {
			"target": Vector2(650, 533.5),
			"outline": [
				Vector2(639, 450), Vector2(652, 433), Vector2(665, 449), Vector2(670, 469),
				Vector2(686, 477), Vector2(697, 498), Vector2(722, 508), Vector2(739, 530),
				Vector2(755, 535), Vector2(783, 536), Vector2(785, 558), Vector2(751, 564),
				Vector2(735, 582), Vector2(710, 597), Vector2(680, 599), Vector2(651, 598),
				Vector2(625, 612), Vector2(586, 620), Vector2(551, 617), Vector2(522, 613),
				Vector2(497, 607), Vector2(478, 600), Vector2(478, 581), Vector2(498, 566),
				Vector2(523, 563), Vector2(531, 544), Vector2(549, 537), Vector2(546, 511),
				Vector2(557, 488), Vector2(578, 490), Vector2(602, 503), Vector2(614, 481),
				Vector2(636, 466),
			],
			"label_position": Vector2(650, 610),
		},
		"zombie_progression": true,
		"unit_archive": true,
		"races": ["zombie"],
	},
}
const RACES := {
	"zombie": {
		"name": "Зомби",
		"unit_types": ZOMBIE_TYPES,
		"description": "Зомби — медлительная, чрезвычайно живучая и постепенно разрастающаяся орда. Они уступают людям в мобильности, боевой подготовке и организованности, но превосходят их в физической выносливости и способности восполнять свою численность посредством заражения. Их сила заключается в неотвратимости, численности и продолжительном противостоянии.",
		"gameplay": "Удерживайте ПКМ, чтобы приказать всей орде идти или атаковать. Для движения с боем зажмите Shift и нажмите ПКМ. Для штурма здания укажите число зомби.",
		"strengths": "Заражённый житель превращается в управляемого зомби.",
		"weaknesses": "Зомби получают ответный урон в ближнем бою и могут погибнуть.",
		"preview": preload("res://scripts/zombie_race_stage.gd"),
		"development_categories": [
			{"id": ZOMBIE_PROGRESSION.MAIN_CATEGORY, "title": "Основное древо"},
			{"id": ZOMBIE_PROGRESSION.RACIAL_ABILITIES, "title": "Расовые способности"},
			{"id": ZOMBIE_PROGRESSION.UNIT_DEVELOPMENT, "title": "Развитие юнитов"},
		],
		"active_perks": [ZOMBIE_PROGRESSION.HUNGER,
			ZOMBIE_PROGRESSION.FORTITUDE, ZOMBIE_PROGRESSION.SPASM, ZOMBIE_PROGRESSION.DECAY,
			ZOMBIE_PROGRESSION.FURY],
		"cursor": {
			"idle": preload("res://assets/ui/cursors/zombie_idle.png"),
			"pressed": preload("res://assets/ui/cursors/zombie_pressed.png"),
			"hotspot": Vector2(3, 3),
		},
	},
	"human": {
		"name": "Люди",
		"unit_types": HUMAN_TYPES,
		"active_perks": [],
	},
}
