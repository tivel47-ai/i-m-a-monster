extends RefCounted

enum Variant { BROWN, OLIVE, FLAX }

const OLIVE_GRIPS = preload("res://assets/sprites/characters/peasant/olive/grips.gd")
const FLAX_GRIPS = preload("res://assets/sprites/characters/peasant/flax/grips.gd")
const ATLASES := {
	Variant.OLIVE: {
		&"body": preload("res://assets/sprites/characters/peasant/olive/frames.png"),
		&"bow": preload("res://assets/sprites/characters/peasant/olive/bow.png"),
		&"bell": preload("res://assets/sprites/characters/peasant/olive/bell.png"),
		&"well": preload("res://assets/sprites/characters/peasant/olive/well.png"),
		&"conversion": preload("res://assets/sprites/characters/peasant/olive/conversion.png"),
	},
	Variant.FLAX: {
		&"body": preload("res://assets/sprites/characters/peasant/flax/frames.png"),
		&"bow": preload("res://assets/sprites/characters/peasant/flax/bow.png"),
		&"bell": preload("res://assets/sprites/characters/peasant/flax/bell.png"),
		&"well": preload("res://assets/sprites/characters/peasant/flax/well.png"),
		&"conversion": preload("res://assets/sprites/characters/peasant/flax/conversion.png"),
	},
}


static func atlas(appearance: int, action: StringName, default_atlas: Texture2D) -> Texture2D:
	return ATLASES.get(appearance, {}).get(action, default_atlas)


static func grips(appearance: int) -> GDScript:
	match appearance:
		Variant.OLIVE: return OLIVE_GRIPS
		Variant.FLAX: return FLAX_GRIPS
	return null
