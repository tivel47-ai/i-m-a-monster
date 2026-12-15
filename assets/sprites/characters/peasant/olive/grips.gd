extends RefCounted

# Palm centers sampled against the matching outfit atlases in cell coordinates.
const BODY := [
	[ # 0
		Vector4i(64, 74, 96, 73), Vector4i(69, 71, 96, 64), Vector4i(74, 75, 91, 70), Vector4i(80, 79, 88, 69),
		Vector4i(82, 77, 89, 70), Vector4i(70, 75, 90, 67), Vector4i(72, 76, 89, 68), Vector4i(93, 73, 69, 73),
	],
	[ # 1
		Vector4i(96, 75, 64, 75), Vector4i(64, 76, 91, 66), Vector4i(69, 78, 90, 70), Vector4i(77, 76, 86, 67),
		Vector4i(79, 75, 90, 68), Vector4i(84, 76, 75, 70), Vector4i(91, 73, 65, 66), Vector4i(94, 73, 64, 66),
	],
	[ # 2
		Vector4i(70, 75, 97, 69), Vector4i(71, 75, 98, 68), Vector4i(71, 75, 97, 68), Vector4i(69, 75, 98, 68),
		Vector4i(70, 76, 99, 69), Vector4i(71, 76, 97, 69), Vector4i(70, 75, 96, 68), Vector4i(70, 75, 97, 69),
	],
	[ # 3
		Vector4i(69, 75, 96, 68), Vector4i(70, 75, 96, 68), Vector4i(69, 76, 97, 70), Vector4i(69, 76, 98, 70),
		Vector4i(70, 75, 96, 68), Vector4i(70, 74, 97, 69), Vector4i(70, 75, 98, 69), Vector4i(70, 76, 98, 68),
	],
	[ # 4
		Vector4i(63, 72, 95, 71), Vector4i(63, 73, 96, 72), Vector4i(64, 72, 96, 72), Vector4i(63, 71, 97, 73),
		Vector4i(64, 71, 97, 72), Vector4i(64, 70, 97, 71), Vector4i(65, 71, 98, 71), Vector4i(64, 72, 96, 71),
		Vector4i(65, 72, 96, 73), Vector4i(64, 73, 96, 73), Vector4i(64, 73, 96, 74), Vector4i(63, 73, 96, 74),
	],
	[ # 5
		Vector4i(66, 70, 101, 69), Vector4i(69, 69, 99, 62), Vector4i(68, 59, 100, 64), Vector4i(62, 70, 96, 68),
		Vector4i(68, 73, 96, 62), Vector4i(64, 67, 99, 68), Vector4i(69, 68, 98, 58), Vector4i(67, 65, 97, 67),
		Vector4i(59, 67, 95, 67), Vector4i(65, 71, 93, 64),
	],
	[ # 6
		Vector4i(68, 74, 91, 69), Vector4i(71, 73, 93, 71), Vector4i(75, 70, 91, 73), Vector4i(78, 74, 89, 69),
		Vector4i(79, 74, 91, 69), Vector4i(76, 74, 92, 69), Vector4i(74, 72, 93, 71), Vector4i(78, 74, 90, 68),
		Vector4i(77, 74, 89, 69), Vector4i(74, 71, 92, 69), Vector4i(75, 73, 91, 69), Vector4i(77, 73, 90, 67),
	],
	[ # 7
		Vector4i(64, 72, 102, 68), Vector4i(62, 74, 96, 66), Vector4i(104, 58, 94, 61), Vector4i(58, 66, 103, 64),
		Vector4i(95, 77, 84, 68), Vector4i(76, 78, 93, 77), Vector4i(86, 78, 100, 69), Vector4i(61, 68, 101, 57),
		Vector4i(57, 59, 103, 61), Vector4i(92, 76, 83, 70),
	],
	[ # 8
		Vector4i(74, 76, 87, 71), Vector4i(75, 73, 87, 68), Vector4i(75, 71, 86, 69), Vector4i(83, 73, 91, 69),
		Vector4i(84, 76, 87, 70), Vector4i(85, 75, 89, 73), Vector4i(81, 75, 88, 72), Vector4i(88, 72, 79, 68),
		Vector4i(88, 73, 81, 70), Vector4i(88, 72, 79, 70), Vector4i(84, 78, 89, 72), Vector4i(83, 77, 88, 72),
	],
	[ # 9
		Vector4i(64, 73, 101, 68), Vector4i(74, 76, 97, 64), Vector4i(102, 57, 93, 66), Vector4i(60, 66, 103, 61),
		Vector4i(99, 70, 89, 67), Vector4i(79, 76, 90, 72), Vector4i(85, 75, 97, 66), Vector4i(54, 68, 100, 55),
		Vector4i(61, 66, 101, 61), Vector4i(92, 74, 86, 69),
	],
	[ # 10
		Vector4i(103, 70, 67, 66), Vector4i(103, 72, 70, 71), Vector4i(96, 72, 64, 69), Vector4i(96, 73, 64, 70),
		Vector4i(103, 71, 68, 69), Vector4i(98, 71, 66, 67), Vector4i(102, 71, 64, 67), Vector4i(104, 71, 64, 69),
		Vector4i(98, 73, 66, 67), Vector4i(92, 75, 66, 66), Vector4i(95, 74, 66, 65), Vector4i(103, 73, 67, 66),
	],
	[ # 11
		Vector4i(105, 65, 62, 65), Vector4i(100, 66, 61, 69), Vector4i(110, 52, 60, 71), Vector4i(107, 60, 66, 61),
		Vector4i(107, 78, 60, 70), Vector4i(95, 73, 71, 66), Vector4i(104, 60, 60, 66), Vector4i(109, 56, 64, 56),
		Vector4i(104, 61, 59, 60), Vector4i(95, 75, 62, 63),
	],
	[ # 12
		Vector4i(100, 66, 65, 71), Vector4i(100, 67, 66, 72), Vector4i(98, 68, 69, 71), Vector4i(102, 72, 65, 67),
		Vector4i(99, 72, 69, 69), Vector4i(100, 65, 67, 70), Vector4i(102, 66, 69, 70), Vector4i(98, 69, 69, 71),
		Vector4i(98, 69, 69, 68), Vector4i(98, 70, 70, 69), Vector4i(100, 69, 69, 68), Vector4i(97, 71, 69, 70),
	],
	[ # 13
		Vector4i(98, 66, 61, 65), Vector4i(96, 61, 67, 64), Vector4i(94, 54, 65, 59), Vector4i(99, 60, 57, 66),
		Vector4i(99, 63, 63, 62), Vector4i(97, 69, 63, 63), Vector4i(98, 56, 63, 62), Vector4i(91, 54, 61, 63),
		Vector4i(95, 54, 61, 63), Vector4i(101, 66, 63, 65),
	],
	[ # 14
		Vector4i(65, 75, 95, 71), Vector4i(76, 69, 102, 65), Vector4i(75, 63, 99, 59), Vector4i(71, 63, 100, 66),
		Vector4i(121, 52, 94, 61), Vector4i(84, 60, 106, 66), Vector4i(71, 71, 98, 69), Vector4i(66, 73, 92, 70),
	],
	[ # 15
		Vector4i(63, 75, 96, 71), Vector4i(79, 56, 102, 69), Vector4i(82, 16, 104, 76), Vector4i(90, 22, 103, 78),
		Vector4i(107, 81, 88, 75), Vector4i(97, 96, 100, 83), Vector4i(79, 64, 101, 68), Vector4i(64, 74, 97, 71),
	],
	[ # 16
		Vector4i(65, 72, 94, 70), Vector4i(77, 57, 101, 53), Vector4i(79, 63, 100, 59), Vector4i(90, 64, 117, 55),
		Vector4i(110, 57, 125, 48), Vector4i(105, 63, 122, 53), Vector4i(82, 64, 103, 66), Vector4i(67, 73, 97, 75),
	],
	[ # 17
		Vector4i(64, 73, 92, 67), Vector4i(64, 66, 94, 51), Vector4i(77, 67, 104, 65), Vector4i(77, 80, 92, 77),
		Vector4i(69, 74, 93, 70), Vector4i(62, 71, 94, 70),
	],
	[], # 18
	[], # 19
	[ # 20
		Vector4i(86, 72, 65, 69), Vector4i(100, 62, 78, 66), Vector4i(101, 52, 72, 67), Vector4i(99, 61, 74, 63),
		Vector4i(123, 35, 103, 46), Vector4i(113, 49, 85, 60), Vector4i(100, 62, 78, 64), Vector4i(86, 72, 64, 68),
	],
	[ # 21
		Vector4i(87, 74, 63, 69), Vector4i(99, 58, 80, 64), Vector4i(86, 16, 89, 76), Vector4i(98, 23, 93, 77),
		Vector4i(121, 76, 88, 63), Vector4i(119, 87, 93, 57), Vector4i(101, 62, 76, 62), Vector4i(86, 72, 64, 68),
	],
	[ # 22
		Vector4i(88, 73, 65, 68), Vector4i(108, 48, 98, 43), Vector4i(109, 42, 103, 42), Vector4i(113, 47, 104, 42),
		Vector4i(127, 32, 115, 26), Vector4i(120, 41, 108, 35), Vector4i(102, 56, 74, 62), Vector4i(87, 73, 66, 68),
	],
	[ # 23
		Vector4i(87, 70, 67, 65), Vector4i(90, 52, 78, 46), Vector4i(100, 63, 85, 50), Vector4i(90, 80, 70, 62),
		Vector4i(85, 71, 67, 68), Vector4i(90, 75, 66, 67),
	],
]

const BOW := [
	[ # 0
		Vector4i(96, 73, 64, 74), Vector4i(91, 58, 75, 55), Vector4i(89, 56, 70, 39), Vector4i(89, 56, 70, 39),
		Vector4i(89, 56, 70, 39), Vector4i(91, 57, 61, 35), Vector4i(91, 58, 75, 55), Vector4i(96, 73, 64, 74),
	],
	[ # 1
		Vector4i(91, 70, 74, 75), Vector4i(98, 44, 77, 52), Vector4i(103, 47, 71, 36), Vector4i(103, 47, 71, 36),
		Vector4i(103, 47, 71, 36), Vector4i(103, 49, 62, 35), Vector4i(98, 44, 77, 52), Vector4i(91, 70, 74, 75),
	],
	[ # 2
		Vector4i(89, 70, 82, 77), Vector4i(103, 41, 90, 51), Vector4i(110, 39, 77, 38), Vector4i(110, 39, 77, 38),
		Vector4i(110, 39, 77, 38), Vector4i(111, 40, 69, 36), Vector4i(103, 41, 90, 51), Vector4i(89, 70, 82, 77),
	],
	[ # 3
		Vector4i(86, 72, 65, 69), Vector4i(100, 41, 94, 51), Vector4i(108, 31, 80, 37), Vector4i(108, 31, 80, 37),
		Vector4i(108, 31, 80, 37), Vector4i(110, 32, 72, 36), Vector4i(100, 41, 94, 51), Vector4i(86, 72, 65, 69),
	],
	[ # 4
		Vector4i(64, 75, 96, 75), Vector4i(62, 42, 86, 42), Vector4i(59, 23, 89, 36), Vector4i(59, 23, 89, 36),
		Vector4i(59, 23, 89, 36), Vector4i(56, 30, 95, 37), Vector4i(62, 42, 86, 42), Vector4i(64, 75, 96, 75),
	],
	[ # 5
		Vector4i(69, 78, 90, 70), Vector4i(67, 35, 69, 50), Vector4i(55, 25, 89, 37), Vector4i(55, 25, 89, 37),
		Vector4i(55, 25, 89, 37), Vector4i(54, 28, 97, 36), Vector4i(67, 35, 69, 50), Vector4i(69, 78, 90, 70),
	],
	[ # 6
		Vector4i(79, 75, 90, 68), Vector4i(51, 43, 65, 55), Vector4i(43, 37, 81, 40), Vector4i(43, 37, 81, 40),
		Vector4i(43, 37, 81, 40), Vector4i(44, 37, 91, 33), Vector4i(51, 43, 65, 55), Vector4i(79, 75, 90, 68),
	],
	[ # 7
		Vector4i(91, 73, 65, 66), Vector4i(53, 52, 78, 53), Vector4i(45, 43, 84, 38), Vector4i(45, 43, 84, 38),
		Vector4i(45, 43, 84, 38), Vector4i(49, 44, 91, 34), Vector4i(53, 52, 78, 53), Vector4i(91, 73, 65, 66),
	],
]

const BELL := [
	Vector2(52, 42),
	Vector2(55, 65),
	Vector2(59, 87),
]

# Crank contact positions relative to the foot anchor, in world units.
const CRANK := [
	Vector2(6.3, -16.38),
	Vector2(6.3, -15.372),
	Vector2(5.292, -13.608),
	Vector2(3.78, -10.08),
	Vector2(6.048, -16.38),
	Vector2(6.048, -20.916),
]

const HEARTH := Vector2(-17, -35)
