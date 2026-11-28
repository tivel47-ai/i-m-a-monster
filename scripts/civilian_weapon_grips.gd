extends RefCounted

# Sampled palm centers in the original 160 x 128 cells. XY is the near hand, ZW is the far hand.
# Rows match the source atlases. Ground anchors, face and clothing come from the original sprites.
const PEASANT := [
	[ # 0
		Vector4i(64, 73, 97, 71), Vector4i(69, 70, 97, 66), Vector4i(73, 74, 91, 69), Vector4i(79, 77, 88, 69),
		Vector4i(82, 75, 89, 69), Vector4i(71, 75, 91, 67), Vector4i(72, 75, 90, 68), Vector4i(93, 73, 69, 73),
	],
	[ # 1
		Vector4i(96, 74, 64, 74), Vector4i(65, 75, 92, 66), Vector4i(70, 77, 91, 70), Vector4i(77, 75, 85, 67),
		Vector4i(79, 74, 90, 68), Vector4i(84, 75, 75, 70), Vector4i(91, 72, 66, 65), Vector4i(93, 73, 63, 68),
	],
	[ # 2
		Vector4i(69, 74, 98, 68), Vector4i(69, 74, 98, 67), Vector4i(69, 73, 98, 67), Vector4i(68, 73, 98, 67),
		Vector4i(68, 73, 99, 67), Vector4i(69, 74, 97, 68), Vector4i(69, 74, 96, 68), Vector4i(69, 74, 97, 68),
	],
	[ # 3
		Vector4i(69, 74, 97, 67), Vector4i(69, 73, 96, 67), Vector4i(68, 75, 98, 69), Vector4i(68, 75, 98, 69),
		Vector4i(69, 74, 96, 68), Vector4i(69, 73, 97, 68), Vector4i(69, 74, 98, 68), Vector4i(69, 74, 98, 67),
	],
	[ # 4
		Vector4i(63, 71, 96, 70), Vector4i(64, 72, 97, 71), Vector4i(64, 72, 97, 72), Vector4i(64, 72, 98, 72),
		Vector4i(64, 71, 98, 71), Vector4i(64, 71, 98, 70), Vector4i(64, 71, 97, 70), Vector4i(65, 71, 96, 71),
		Vector4i(64, 71, 96, 72), Vector4i(64, 72, 96, 72), Vector4i(64, 72, 96, 72), Vector4i(64, 72, 96, 72),
	],
	[ # 5
		Vector4i(66, 68, 101, 67), Vector4i(69, 68, 99, 61), Vector4i(67, 58, 100, 63), Vector4i(63, 70, 97, 68),
		Vector4i(67, 72, 96, 63), Vector4i(64, 67, 99, 68), Vector4i(68, 68, 98, 58), Vector4i(68, 64, 97, 66),
		Vector4i(59, 66, 96, 67), Vector4i(66, 72, 94, 65),
	],
	[ # 6
		Vector4i(67, 74, 93, 68), Vector4i(71, 72, 94, 70), Vector4i(74, 70, 91, 72), Vector4i(77, 73, 89, 68),
		Vector4i(79, 73, 91, 68), Vector4i(77, 73, 93, 68), Vector4i(75, 71, 94, 70), Vector4i(78, 73, 90, 67),
		Vector4i(78, 72, 89, 69), Vector4i(75, 71, 91, 68), Vector4i(75, 72, 91, 68), Vector4i(76, 72, 89, 67),
	],
	[ # 7
		Vector4i(62, 73, 102, 68), Vector4i(61, 74, 97, 66), Vector4i(105, 57, 94, 60), Vector4i(58, 65, 104, 63),
		Vector4i(94, 76, 83, 67), Vector4i(77, 78, 94, 78), Vector4i(86, 77, 101, 69), Vector4i(60, 66, 102, 65),
		Vector4i(57, 58, 103, 60), Vector4i(93, 76, 83, 70),
	],
	[ # 8
		Vector4i(74, 76, 87, 71), Vector4i(74, 73, 87, 69), Vector4i(76, 71, 87, 70), Vector4i(82, 73, 90, 70),
		Vector4i(84, 75, 87, 70), Vector4i(84, 76, 88, 73), Vector4i(81, 74, 88, 72), Vector4i(88, 72, 79, 68),
		Vector4i(88, 74, 81, 70), Vector4i(86, 73, 78, 70), Vector4i(84, 77, 89, 73), Vector4i(82, 76, 88, 72),
	],
	[ # 9
		Vector4i(65, 73, 102, 68), Vector4i(73, 76, 105, 65), Vector4i(103, 58, 92, 66), Vector4i(60, 66, 103, 61),
		Vector4i(99, 70, 88, 67), Vector4i(79, 76, 90, 72), Vector4i(85, 74, 97, 66), Vector4i(55, 68, 99, 63),
		Vector4i(61, 65, 101, 61), Vector4i(93, 74, 86, 67),
	],
	[ # 10
		Vector4i(103, 70, 67, 66), Vector4i(103, 72, 69, 70), Vector4i(96, 72, 64, 68), Vector4i(96, 73, 64, 69),
		Vector4i(102, 71, 67, 68), Vector4i(97, 71, 66, 67), Vector4i(102, 70, 65, 67), Vector4i(103, 70, 65, 68),
		Vector4i(97, 72, 66, 67), Vector4i(94, 73, 66, 66), Vector4i(96, 73, 67, 66), Vector4i(102, 72, 68, 66),
	],
	[ # 11
		Vector4i(105, 64, 58, 72), Vector4i(100, 65, 61, 68), Vector4i(111, 58, 60, 71), Vector4i(107, 58, 58, 65),
		Vector4i(106, 77, 60, 68), Vector4i(95, 73, 71, 65), Vector4i(94, 68, 60, 67), Vector4i(107, 63, 62, 55),
		Vector4i(104, 59, 57, 56), Vector4i(98, 74, 64, 63),
	],
	[ # 12
		Vector4i(101, 67, 65, 71), Vector4i(100, 66, 66, 72), Vector4i(98, 68, 68, 70), Vector4i(101, 71, 66, 67),
		Vector4i(100, 70, 68, 69), Vector4i(99, 65, 67, 71), Vector4i(100, 66, 69, 70), Vector4i(98, 68, 70, 70),
		Vector4i(97, 69, 70, 67), Vector4i(97, 69, 70, 69), Vector4i(98, 69, 68, 68), Vector4i(98, 71, 69, 70),
	],
	[ # 13
		Vector4i(99, 64, 62, 62), Vector4i(96, 60, 67, 63), Vector4i(95, 52, 63, 57), Vector4i(101, 57, 58, 63),
		Vector4i(100, 61, 61, 61), Vector4i(99, 68, 62, 61), Vector4i(97, 64, 62, 60), Vector4i(92, 52, 61, 61),
		Vector4i(96, 53, 60, 59), Vector4i(99, 63, 61, 63),
	],
	[ # 14
		Vector4i(64, 75, 95, 70), Vector4i(75, 69, 102, 64), Vector4i(74, 63, 99, 59), Vector4i(71, 63, 101, 65),
		Vector4i(121, 52, 94, 61), Vector4i(84, 60, 107, 66), Vector4i(70, 71, 98, 69), Vector4i(66, 73, 92, 69),
	],
	[ # 15
		Vector4i(63, 75, 96, 70), Vector4i(78, 55, 101, 69), Vector4i(81, 15, 103, 75), Vector4i(90, 21, 102, 77),
		Vector4i(107, 81, 88, 75), Vector4i(96, 96, 100, 83), Vector4i(79, 64, 100, 68), Vector4i(64, 74, 97, 70),
	],
	[ # 16
		Vector4i(64, 74, 95, 71), Vector4i(76, 57, 100, 53), Vector4i(79, 61, 99, 58), Vector4i(91, 62, 110, 67),
		Vector4i(111, 55, 126, 48), Vector4i(104, 65, 123, 55), Vector4i(82, 62, 103, 65), Vector4i(67, 75, 97, 73),
	],
	[ # 17
		Vector4i(64, 74, 94, 68), Vector4i(66, 65, 94, 56), Vector4i(77, 68, 103, 65), Vector4i(77, 80, 92, 79),
		Vector4i(68, 73, 92, 70), Vector4i(62, 73, 94, 71),
	],
	[], # 18, fall
	[], # 19, fall
	[ # 20
		Vector4i(87, 72, 65, 69), Vector4i(100, 62, 77, 66), Vector4i(101, 52, 72, 68), Vector4i(98, 61, 74, 64),
		Vector4i(123, 33, 103, 45), Vector4i(113, 47, 85, 60), Vector4i(100, 62, 78, 64), Vector4i(87, 72, 65, 68),
	],
	[ # 21
		Vector4i(88, 73, 65, 69), Vector4i(99, 57, 80, 64), Vector4i(84, 15, 87, 75), Vector4i(99, 21, 93, 76),
		Vector4i(122, 75, 88, 63), Vector4i(118, 87, 93, 57), Vector4i(101, 62, 76, 62), Vector4i(87, 72, 65, 69),
	],
	[ # 22
		Vector4i(88, 73, 65, 69), Vector4i(108, 48, 98, 42), Vector4i(110, 42, 98, 35), Vector4i(113, 46, 104, 42),
		Vector4i(126, 32, 114, 26), Vector4i(119, 41, 107, 35), Vector4i(102, 56, 74, 62), Vector4i(87, 73, 66, 68),
	],
	[ # 23
		Vector4i(87, 70, 66, 65), Vector4i(90, 52, 78, 45), Vector4i(99, 63, 84, 51), Vector4i(89, 80, 70, 62),
		Vector4i(85, 71, 67, 68), Vector4i(90, 75, 66, 67),
	],
]

const ARTISAN := [
	[ # 0
		Vector4i(62, 75, 99, 74), Vector4i(63, 78, 97, 68), Vector4i(69, 79, 93, 68), Vector4i(74, 80, 93, 68),
		Vector4i(79, 80, 90, 68), Vector4i(93, 79, 66, 71), Vector4i(95, 78, 69, 70), Vector4i(101, 70, 68, 69),
	],
	[ # 1
		Vector4i(93, 78, 58, 76), Vector4i(64, 77, 96, 67), Vector4i(64, 82, 92, 66), Vector4i(69, 78, 89, 66),
		Vector4i(71, 78, 90, 66), Vector4i(83, 79, 80, 67), Vector4i(92, 76, 65, 69), Vector4i(96, 78, 64, 70),
	],
	[ # 2
		Vector4i(68, 78, 98, 69), Vector4i(70, 77, 97, 68), Vector4i(69, 77, 97, 68), Vector4i(68, 76, 98, 68),
		Vector4i(68, 77, 98, 68), Vector4i(67, 79, 98, 68), Vector4i(67, 78, 98, 68), Vector4i(67, 79, 98, 68),
	],
	[ # 3
		Vector4i(67, 77, 98, 68), Vector4i(67, 75, 97, 67), Vector4i(67, 79, 98, 69), Vector4i(68, 77, 99, 68),
		Vector4i(67, 78, 98, 68), Vector4i(67, 79, 97, 70), Vector4i(67, 79, 97, 67), Vector4i(67, 78, 97, 68),
	],
	[ # 4
		Vector4i(62, 75, 98, 71), Vector4i(62, 77, 99, 70), Vector4i(62, 76, 99, 74), Vector4i(64, 71, 102, 75),
		Vector4i(65, 75, 103, 69), Vector4i(64, 75, 101, 67), Vector4i(60, 73, 102, 68), Vector4i(66, 76, 102, 71),
		Vector4i(62, 79, 100, 72), Vector4i(62, 77, 97, 75), Vector4i(63, 77, 97, 76), Vector4i(61, 72, 94, 67),
	],
	[ # 5
		Vector4i(64, 72, 98, 63), Vector4i(68, 70, 97, 60), Vector4i(62, 62, 92, 60), Vector4i(64, 65, 97, 60),
		Vector4i(62, 65, 92, 56), Vector4i(62, 68, 88, 63), Vector4i(70, 64, 96, 63), Vector4i(69, 60, 100, 64),
		Vector4i(64, 60, 99, 61), Vector4i(69, 66, 91, 63),
	],
	[ # 6
		Vector4i(71, 72, 101, 66), Vector4i(69, 73, 96, 64), Vector4i(73, 71, 93, 63), Vector4i(80, 71, 89, 64),
		Vector4i(84, 72, 90, 66), Vector4i(83, 72, 95, 65), Vector4i(81, 71, 91, 62), Vector4i(83, 72, 89, 65),
		Vector4i(82, 73, 93, 68), Vector4i(77, 73, 93, 66), Vector4i(72, 73, 90, 66), Vector4i(75, 71, 99, 64),
	],
	[ # 7
		Vector4i(62, 69, 105, 62), Vector4i(73, 71, 100, 71), Vector4i(86, 72, 99, 65), Vector4i(67, 69, 101, 68),
		Vector4i(60, 70, 106, 62), Vector4i(67, 55, 110, 59), Vector4i(82, 71, 104, 65), Vector4i(61, 68, 100, 63),
		Vector4i(59, 57, 106, 55), Vector4i(60, 71, 104, 64),
	],
	[ # 8
		Vector4i(70, 69, 102, 63), Vector4i(70, 70, 100, 60), Vector4i(70, 71, 99, 64), Vector4i(74, 69, 95, 64),
		Vector4i(71, 73, 98, 64), Vector4i(79, 72, 98, 61), Vector4i(87, 71, 95, 61), Vector4i(83, 69, 93, 61),
		Vector4i(84, 68, 95, 61), Vector4i(85, 70, 95, 63), Vector4i(88, 69, 98, 62), Vector4i(93, 63, 87, 62),
	],
	[ # 9
		Vector4i(68, 71, 104, 60), Vector4i(71, 74, 106, 61), Vector4i(100, 58, 88, 59), Vector4i(103, 59, 98, 70),
		Vector4i(112, 63, 59, 65), Vector4i(66, 67, 105, 56), Vector4i(100, 60, 96, 64), Vector4i(64, 72, 101, 57),
		Vector4i(105, 57, 93, 66), Vector4i(67, 61, 96, 55),
	],
	[ # 10
		Vector4i(102, 72, 69, 67), Vector4i(101, 74, 69, 65), Vector4i(99, 70, 75, 63), Vector4i(97, 72, 77, 66),
		Vector4i(101, 68, 79, 68), Vector4i(101, 69, 85, 62), Vector4i(105, 64, 70, 66), Vector4i(100, 69, 68, 67),
		Vector4i(95, 72, 69, 65), Vector4i(97, 73, 68, 63), Vector4i(97, 70, 71, 62), Vector4i(90, 72, 75, 61),
	],
	[ # 11
		Vector4i(105, 62, 58, 73), Vector4i(103, 61, 67, 69), Vector4i(102, 65, 67, 60), Vector4i(102, 65, 64, 65),
		Vector4i(107, 59, 60, 66), Vector4i(96, 70, 88, 67), Vector4i(103, 65, 57, 70), Vector4i(106, 65, 62, 65),
		Vector4i(100, 60, 69, 60), Vector4i(100, 60, 64, 66),
	],
	[ # 12
		Vector4i(93, 71, 58, 71), Vector4i(95, 69, 60, 71), Vector4i(93, 71, 60, 68), Vector4i(98, 71, 62, 66),
		Vector4i(97, 68, 61, 71), Vector4i(98, 68, 60, 72), Vector4i(96, 69, 61, 70), Vector4i(99, 70, 64, 75),
		Vector4i(98, 71, 62, 73), Vector4i(93, 71, 62, 75), Vector4i(100, 70, 62, 71), Vector4i(94, 73, 62, 67),
	],
	[ # 13
		Vector4i(101, 54, 57, 64), Vector4i(98, 48, 60, 63), Vector4i(101, 55, 59, 72), Vector4i(99, 58, 57, 70),
		Vector4i(99, 53, 63, 64), Vector4i(98, 63, 62, 65), Vector4i(98, 57, 65, 61), Vector4i(103, 60, 61, 67),
		Vector4i(105, 60, 57, 59), Vector4i(95, 55, 64, 67),
	],
	[ # 14
		Vector4i(70, 78, 93, 64), Vector4i(80, 64, 98, 58), Vector4i(77, 65, 98, 61), Vector4i(75, 57, 103, 52),
		Vector4i(127, 55, 97, 54), Vector4i(84, 64, 100, 60), Vector4i(69, 79, 97, 67), Vector4i(71, 77, 93, 67),
	],
	[ # 15
		Vector4i(70, 78, 95, 64), Vector4i(82, 48, 94, 53), Vector4i(96, 45, 89, 52), Vector4i(83, 16, 93, 21),
		Vector4i(100, 80, 107, 72), Vector4i(97, 84, 102, 74), Vector4i(72, 74, 94, 61), Vector4i(70, 78, 96, 66),
	],
	[ # 16
		Vector4i(70, 75, 95, 64), Vector4i(78, 51, 99, 44), Vector4i(81, 48, 105, 43), Vector4i(96, 56, 114, 54),
		Vector4i(123, 59, 131, 52), Vector4i(89, 59, 111, 56), Vector4i(69, 79, 95, 69), Vector4i(70, 78, 93, 66),
	],
	[ # 17
		Vector4i(70, 76, 94, 64), Vector4i(72, 50, 98, 44), Vector4i(84, 52, 101, 53), Vector4i(78, 70, 101, 66),
		Vector4i(77, 67, 93, 61), Vector4i(73, 75, 93, 64),
	],
	[], # 18, fall
	[], # 19, fall
	[ # 20
		Vector4i(95, 79, 66, 71), Vector4i(92, 68, 73, 59), Vector4i(86, 66, 97, 61), Vector4i(99, 63, 80, 67),
		Vector4i(127, 47, 108, 52), Vector4i(102, 61, 74, 61), Vector4i(93, 78, 70, 72), Vector4i(95, 78, 67, 73),
	],
	[ # 21
		Vector4i(95, 78, 66, 70), Vector4i(99, 57, 78, 63), Vector4i(101, 54, 75, 57), Vector4i(91, 16, 81, 22),
		Vector4i(117, 63, 104, 57), Vector4i(109, 78, 99, 75), Vector4i(94, 73, 70, 67), Vector4i(95, 79, 66, 70),
	],
	[ # 22
		Vector4i(95, 78, 67, 71), Vector4i(99, 51, 94, 44), Vector4i(103, 48, 95, 40), Vector4i(115, 48, 104, 40),
		Vector4i(129, 42, 116, 34), Vector4i(110, 47, 103, 40), Vector4i(95, 78, 68, 69), Vector4i(95, 78, 65, 70),
	],
	[ # 23
		Vector4i(94, 77, 66, 71), Vector4i(99, 53, 83, 37), Vector4i(92, 42, 83, 33), Vector4i(92, 71, 100, 61),
		Vector4i(107, 58, 91, 52), Vector4i(93, 72, 64, 66),
	],
]

# Left bow palm (XY) and right draw palm (ZW) in the eight dedicated cels per view.
const PEASANT_BOW := [
	[
		Vector4i(97, 71, 64, 73), Vector4i(91, 58, 75, 55), Vector4i(89, 56, 70, 39), Vector4i(89, 56, 70, 39),
		Vector4i(89, 56, 70, 39), Vector4i(92, 56, 62, 35), Vector4i(91, 58, 75, 55), Vector4i(97, 71, 64, 73),
	],
	[
		Vector4i(91, 69, 73, 74), Vector4i(98, 44, 77, 52), Vector4i(102, 47, 72, 36), Vector4i(102, 47, 72, 36),
		Vector4i(102, 47, 72, 36), Vector4i(103, 48, 63, 34), Vector4i(98, 44, 77, 52), Vector4i(91, 69, 73, 74),
	],
	[
		Vector4i(89, 69, 82, 75), Vector4i(103, 41, 90, 51), Vector4i(110, 39, 77, 38), Vector4i(110, 39, 77, 38),
		Vector4i(110, 39, 77, 38), Vector4i(111, 40, 69, 36), Vector4i(103, 41, 90, 51), Vector4i(89, 69, 82, 75),
	],
	[
		Vector4i(65, 69, 87, 72), Vector4i(100, 39, 94, 50), Vector4i(108, 31, 80, 37), Vector4i(108, 31, 80, 37),
		Vector4i(108, 31, 80, 37), Vector4i(110, 33, 72, 36), Vector4i(100, 39, 94, 50), Vector4i(65, 69, 87, 72),
	],
	[
		Vector4i(64, 74, 96, 74), Vector4i(63, 41, 86, 42), Vector4i(59, 24, 88, 36), Vector4i(59, 24, 88, 36),
		Vector4i(59, 24, 88, 36), Vector4i(55, 29, 94, 36), Vector4i(63, 41, 86, 42), Vector4i(64, 74, 96, 74),
	],
	[
		Vector4i(70, 77, 91, 70), Vector4i(66, 35, 68, 51), Vector4i(54, 24, 89, 36), Vector4i(54, 24, 89, 36),
		Vector4i(54, 24, 89, 36), Vector4i(53, 28, 98, 36), Vector4i(66, 35, 68, 51), Vector4i(70, 77, 91, 70),
	],
	[
		Vector4i(79, 74, 90, 68), Vector4i(52, 42, 66, 54), Vector4i(44, 35, 81, 39), Vector4i(44, 35, 81, 39),
		Vector4i(44, 35, 81, 39), Vector4i(43, 36, 90, 33), Vector4i(52, 42, 66, 54), Vector4i(79, 74, 90, 68),
	],
	[
		Vector4i(91, 72, 66, 65), Vector4i(53, 51, 78, 52), Vector4i(46, 41, 84, 37), Vector4i(46, 41, 84, 37),
		Vector4i(46, 41, 84, 37), Vector4i(48, 43, 91, 33), Vector4i(53, 51, 78, 52), Vector4i(91, 72, 66, 65),
	],
]

const ARTISAN_BOW := [
	[
		Vector4i(99, 74, 62, 75), Vector4i(90, 61, 71, 54), Vector4i(92, 54, 73, 39), Vector4i(92, 54, 73, 39),
		Vector4i(92, 54, 73, 39), Vector4i(95, 55, 63, 38), Vector4i(90, 61, 71, 54), Vector4i(99, 74, 62, 75),
	],
	[
		Vector4i(93, 68, 69, 79), Vector4i(104, 50, 80, 52), Vector4i(110, 45, 76, 39), Vector4i(110, 45, 76, 39),
		Vector4i(110, 45, 76, 39), Vector4i(109, 45, 62, 35), Vector4i(104, 50, 80, 52), Vector4i(93, 68, 69, 79),
	],
	[
		Vector4i(90, 68, 79, 80), Vector4i(109, 44, 86, 50), Vector4i(113, 40, 79, 38), Vector4i(113, 40, 79, 38),
		Vector4i(113, 40, 79, 38), Vector4i(114, 41, 67, 35), Vector4i(109, 44, 86, 50), Vector4i(90, 68, 79, 80),
	],
	[
		Vector4i(69, 70, 95, 78), Vector4i(106, 34, 99, 50), Vector4i(114, 30, 86, 36), Vector4i(114, 30, 86, 36),
		Vector4i(114, 30, 86, 36), Vector4i(113, 31, 71, 34), Vector4i(106, 34, 99, 50), Vector4i(69, 70, 95, 78),
	],
	[
		Vector4i(58, 76, 93, 78), Vector4i(63, 40, 92, 41), Vector4i(52, 26, 86, 37), Vector4i(52, 26, 86, 37),
		Vector4i(52, 26, 86, 37), Vector4i(47, 30, 93, 37), Vector4i(63, 40, 92, 41), Vector4i(58, 76, 93, 78),
	],
	[
		Vector4i(64, 82, 92, 66), Vector4i(60, 36, 62, 51), Vector4i(46, 25, 88, 36), Vector4i(46, 25, 88, 36),
		Vector4i(46, 25, 88, 36), Vector4i(45, 27, 97, 36), Vector4i(60, 36, 62, 51), Vector4i(64, 82, 92, 66),
	],
	[
		Vector4i(71, 78, 90, 66), Vector4i(48, 41, 63, 53), Vector4i(42, 33, 79, 37), Vector4i(42, 33, 79, 37),
		Vector4i(42, 33, 79, 37), Vector4i(40, 36, 88, 33), Vector4i(48, 41, 63, 53), Vector4i(71, 78, 90, 66),
	],
	[
		Vector4i(92, 76, 65, 69), Vector4i(50, 51, 77, 51), Vector4i(39, 40, 85, 37), Vector4i(39, 40, 85, 37),
		Vector4i(39, 40, 85, 37), Vector4i(42, 43, 92, 33), Vector4i(50, 51, 77, 51), Vector4i(92, 76, 65, 69),
	],
]
