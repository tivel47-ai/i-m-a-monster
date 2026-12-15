extends RefCounted

# Palm centers sampled against the matching outfit atlases in cell coordinates.
const BODY := [
	[ # 0
		Vector4i(65, 73, 95, 72), Vector4i(70, 70, 96, 67), Vector4i(73, 73, 91, 70), Vector4i(80, 79, 90, 70),
		Vector4i(82, 74, 91, 69), Vector4i(71, 75, 91, 67), Vector4i(73, 75, 89, 68), Vector4i(92, 73, 68, 73),
	],
	[ # 1
		Vector4i(94, 74, 66, 74), Vector4i(64, 76, 91, 67), Vector4i(70, 78, 90, 70), Vector4i(76, 75, 84, 68),
		Vector4i(79, 74, 89, 69), Vector4i(85, 76, 74, 69), Vector4i(92, 73, 67, 65), Vector4i(94, 74, 64, 67),
	],
	[ # 2
		Vector4i(70, 76, 96, 69), Vector4i(70, 77, 96, 67), Vector4i(70, 76, 97, 69), Vector4i(69, 77, 97, 68),
		Vector4i(69, 72, 98, 69), Vector4i(70, 77, 95, 70), Vector4i(70, 77, 95, 70), Vector4i(70, 76, 95, 69),
	],
	[ # 3
		Vector4i(70, 77, 95, 66), Vector4i(70, 75, 95, 67), Vector4i(69, 78, 96, 69), Vector4i(69, 78, 97, 69),
		Vector4i(70, 76, 95, 68), Vector4i(70, 75, 96, 68), Vector4i(70, 77, 97, 69), Vector4i(70, 76, 97, 68),
	],
	[ # 4
		Vector4i(63, 72, 97, 71), Vector4i(64, 74, 97, 73), Vector4i(64, 73, 98, 73), Vector4i(63, 73, 99, 74),
		Vector4i(64, 71, 99, 72), Vector4i(64, 72, 98, 69), Vector4i(64, 71, 99, 70), Vector4i(63, 71, 96, 73),
		Vector4i(64, 71, 97, 72), Vector4i(64, 73, 97, 71), Vector4i(63, 74, 97, 72), Vector4i(64, 73, 98, 73),
	],
	[ # 5
		Vector4i(66, 69, 102, 65), Vector4i(69, 68, 98, 61), Vector4i(68, 59, 100, 62), Vector4i(62, 70, 97, 68),
		Vector4i(65, 71, 97, 63), Vector4i(63, 67, 98, 66), Vector4i(68, 68, 98, 58), Vector4i(68, 65, 97, 67),
		Vector4i(58, 67, 96, 68), Vector4i(63, 73, 93, 65),
	],
	[ # 6
		Vector4i(67, 73, 91, 69), Vector4i(71, 72, 94, 71), Vector4i(74, 70, 92, 72), Vector4i(76, 73, 88, 69),
		Vector4i(80, 75, 92, 69), Vector4i(77, 74, 93, 68), Vector4i(74, 71, 91, 70), Vector4i(79, 73, 91, 67),
		Vector4i(79, 73, 89, 70), Vector4i(75, 71, 91, 69), Vector4i(76, 72, 92, 69), Vector4i(76, 73, 90, 68),
	],
	[ # 7
		Vector4i(61, 73, 101, 69), Vector4i(61, 73, 97, 67), Vector4i(105, 57, 95, 60), Vector4i(59, 65, 105, 64),
		Vector4i(93, 77, 82, 69), Vector4i(77, 78, 96, 78), Vector4i(86, 78, 100, 70), Vector4i(58, 68, 101, 59),
		Vector4i(57, 57, 104, 61), Vector4i(92, 78, 82, 72),
	],
	[ # 8
		Vector4i(75, 77, 88, 72), Vector4i(74, 74, 89, 71), Vector4i(77, 72, 87, 71), Vector4i(82, 74, 91, 72),
		Vector4i(86, 75, 87, 70), Vector4i(85, 76, 90, 73), Vector4i(80, 75, 86, 73), Vector4i(90, 73, 80, 67),
		Vector4i(86, 76, 79, 71), Vector4i(85, 75, 76, 71), Vector4i(86, 77, 89, 74), Vector4i(83, 76, 89, 73),
	],
	[ # 9
		Vector4i(64, 73, 102, 69), Vector4i(74, 76, 98, 66), Vector4i(102, 57, 93, 66), Vector4i(60, 67, 103, 64),
		Vector4i(99, 71, 87, 67), Vector4i(78, 77, 88, 73), Vector4i(84, 75, 97, 67), Vector4i(53, 68, 101, 57),
		Vector4i(61, 66, 101, 61), Vector4i(92, 73, 85, 68),
	],
	[ # 10
		Vector4i(103, 69, 67, 65), Vector4i(103, 72, 70, 71), Vector4i(96, 72, 65, 68), Vector4i(96, 73, 65, 68),
		Vector4i(102, 71, 68, 68), Vector4i(97, 71, 66, 67), Vector4i(102, 69, 65, 67), Vector4i(104, 70, 65, 69),
		Vector4i(98, 72, 66, 67), Vector4i(94, 73, 67, 66), Vector4i(95, 73, 68, 66), Vector4i(102, 72, 68, 66),
	],
	[ # 11
		Vector4i(105, 64, 60, 62), Vector4i(101, 64, 62, 67), Vector4i(111, 55, 55, 68), Vector4i(107, 58, 65, 60),
		Vector4i(107, 76, 62, 67), Vector4i(95, 72, 71, 65), Vector4i(104, 59, 59, 65), Vector4i(109, 57, 62, 55),
		Vector4i(104, 58, 56, 55), Vector4i(99, 74, 65, 66),
	],
	[ # 12
		Vector4i(100, 68, 66, 70), Vector4i(100, 66, 67, 73), Vector4i(97, 69, 68, 71), Vector4i(101, 72, 68, 67),
		Vector4i(101, 71, 69, 70), Vector4i(98, 65, 66, 72), Vector4i(100, 64, 70, 70), Vector4i(97, 69, 70, 70),
		Vector4i(97, 70, 71, 67), Vector4i(97, 70, 70, 69), Vector4i(98, 70, 68, 68), Vector4i(98, 71, 70, 70),
	],
	[ # 13
		Vector4i(98, 63, 62, 64), Vector4i(96, 61, 68, 64), Vector4i(93, 54, 64, 57), Vector4i(99, 60, 59, 65),
		Vector4i(98, 62, 62, 61), Vector4i(98, 69, 62, 61), Vector4i(97, 56, 62, 62), Vector4i(91, 53, 61, 63),
		Vector4i(94, 55, 61, 61), Vector4i(97, 56, 62, 65),
	],
	[ # 14
		Vector4i(65, 76, 95, 71), Vector4i(75, 69, 102, 64), Vector4i(74, 64, 98, 60), Vector4i(71, 64, 100, 65),
		Vector4i(121, 53, 93, 60), Vector4i(84, 60, 106, 66), Vector4i(71, 71, 97, 68), Vector4i(66, 73, 92, 69),
	],
	[ # 15
		Vector4i(64, 75, 96, 71), Vector4i(79, 57, 101, 70), Vector4i(82, 16, 103, 75), Vector4i(88, 21, 102, 77),
		Vector4i(106, 82, 86, 75), Vector4i(97, 97, 100, 83), Vector4i(79, 65, 100, 69), Vector4i(65, 74, 97, 72),
	],
	[ # 16
		Vector4i(65, 74, 94, 72), Vector4i(77, 57, 101, 54), Vector4i(79, 61, 98, 58), Vector4i(91, 63, 117, 54),
		Vector4i(111, 55, 126, 48), Vector4i(105, 64, 123, 54), Vector4i(82, 63, 104, 67), Vector4i(67, 75, 97, 75),
	],
	[ # 17
		Vector4i(65, 75, 94, 68), Vector4i(64, 65, 94, 50), Vector4i(76, 68, 104, 67), Vector4i(77, 81, 93, 79),
		Vector4i(69, 73, 92, 71), Vector4i(63, 74, 94, 72),
	],
	[], # 18
	[], # 19
	[ # 20
		Vector4i(87, 71, 66, 70), Vector4i(100, 62, 77, 66), Vector4i(99, 52, 72, 67), Vector4i(97, 61, 74, 64),
		Vector4i(123, 33, 103, 44), Vector4i(113, 46, 86, 60), Vector4i(100, 63, 77, 63), Vector4i(87, 72, 66, 68),
	],
	[ # 21
		Vector4i(88, 72, 65, 69), Vector4i(100, 58, 80, 64), Vector4i(84, 15, 89, 75), Vector4i(98, 21, 93, 76),
		Vector4i(121, 74, 88, 63), Vector4i(119, 86, 93, 57), Vector4i(101, 62, 77, 61), Vector4i(86, 72, 66, 69),
	],
	[ # 22
		Vector4i(87, 72, 66, 70), Vector4i(108, 48, 99, 42), Vector4i(110, 41, 105, 44), Vector4i(113, 46, 104, 42),
		Vector4i(126, 33, 115, 26), Vector4i(120, 41, 109, 35), Vector4i(102, 56, 75, 62), Vector4i(86, 73, 66, 70),
	],
	[ # 23
		Vector4i(87, 70, 68, 65), Vector4i(91, 52, 77, 46), Vector4i(100, 63, 84, 51), Vector4i(89, 80, 69, 62),
		Vector4i(85, 71, 68, 68), Vector4i(89, 75, 68, 69),
	],
]

const BOW := [
	[ # 0
		Vector4i(95, 72, 65, 73), Vector4i(90, 59, 76, 56), Vector4i(88, 58, 70, 41), Vector4i(88, 58, 70, 41),
		Vector4i(88, 58, 70, 41), Vector4i(90, 58, 63, 38), Vector4i(90, 59, 76, 56), Vector4i(95, 72, 65, 73),
	],
	[ # 1
		Vector4i(91, 70, 73, 73), Vector4i(98, 45, 77, 53), Vector4i(101, 48, 72, 38), Vector4i(101, 48, 72, 38),
		Vector4i(101, 48, 72, 38), Vector4i(102, 49, 63, 37), Vector4i(98, 45, 77, 53), Vector4i(91, 70, 73, 73),
	],
	[ # 2
		Vector4i(91, 69, 82, 74), Vector4i(103, 43, 92, 52), Vector4i(109, 40, 76, 40), Vector4i(109, 40, 76, 40),
		Vector4i(109, 40, 76, 40), Vector4i(110, 40, 72, 38), Vector4i(103, 43, 92, 52), Vector4i(91, 69, 82, 74),
	],
	[ # 3
		Vector4i(87, 71, 66, 70), Vector4i(100, 42, 93, 51), Vector4i(108, 33, 81, 38), Vector4i(108, 33, 81, 38),
		Vector4i(108, 33, 81, 38), Vector4i(108, 34, 73, 41), Vector4i(100, 42, 93, 51), Vector4i(87, 71, 66, 70),
	],
	[ # 4
		Vector4i(66, 74, 94, 74), Vector4i(61, 44, 85, 43), Vector4i(58, 25, 89, 37), Vector4i(58, 25, 89, 37),
		Vector4i(58, 25, 89, 37), Vector4i(54, 32, 97, 38), Vector4i(61, 44, 85, 43), Vector4i(66, 74, 94, 74),
	],
	[ # 5
		Vector4i(70, 78, 90, 70), Vector4i(64, 37, 66, 54), Vector4i(53, 26, 89, 37), Vector4i(53, 26, 89, 37),
		Vector4i(53, 26, 89, 37), Vector4i(51, 31, 101, 38), Vector4i(64, 37, 66, 54), Vector4i(70, 78, 90, 70),
	],
	[ # 6
		Vector4i(79, 74, 89, 69), Vector4i(51, 43, 64, 55), Vector4i(43, 39, 80, 39), Vector4i(43, 39, 80, 39),
		Vector4i(43, 39, 80, 39), Vector4i(43, 38, 92, 34), Vector4i(51, 43, 64, 55), Vector4i(79, 74, 89, 69),
	],
	[ # 7
		Vector4i(92, 73, 67, 65), Vector4i(52, 53, 78, 54), Vector4i(43, 44, 85, 39), Vector4i(43, 44, 85, 39),
		Vector4i(43, 44, 85, 39), Vector4i(48, 45, 94, 34), Vector4i(52, 53, 78, 54), Vector4i(92, 73, 67, 65),
	],
]

const BELL := [
	Vector2(52, 43),
	Vector2(55, 64),
	Vector2(59, 87),
]

# Crank contact positions relative to the foot anchor, in world units.
const CRANK := [
	Vector2(6.552, -16.38),
	Vector2(6.3, -15.12),
	Vector2(5.292, -13.356),
	Vector2(3.276, -9.828),
	Vector2(6.3, -15.876),
	Vector2(6.3, -20.664),
]

const HEARTH := Vector2(-17, -35)
