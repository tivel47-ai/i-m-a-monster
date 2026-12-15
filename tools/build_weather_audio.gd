extends SceneTree
## Offline, seeded synthesis of the Mission 01 weather recordings.

const RATE := 24000
const OUT := "res://assets/audio/local/ambience/weather/"


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	var error := _write("rain_open_01", _rain(14.0, Vector3(65.0, 0.55, 0.003), 4381),
		_rain(14.0, Vector3(65.0, 0.53, 0.003), 4382), 0.81)
	for layer in [
		["rain_leaves_01", Vector3(57.0, 0.27, 0.0045), 8317],
		["rain_roof_01", Vector3(32.0, 0.72, 0.0035), 1439],
		["rain_water_01", Vector3(85.0, 0.80, 0.0022), 6293],
	]:
		error |= _write(layer[0], _rain(10.0, layer[1], layer[2]), PackedFloat32Array(), 0.77)
	for index in 2:
		error |= _write("thunder_near_%02d" % (index + 1), _thunder(6.7 + index * 0.7, 0.85, 1857 + index * 811),
			PackedFloat32Array(), 0.81)
		error |= _write("thunder_far_%02d" % (index + 1), _thunder(7.5 + index * 0.5, 0.25, 5119 + index * 207),
			PackedFloat32Array(), 0.81)
	quit(0 if error == OK else 1)


func _rain(seconds: float, acoustic: Vector3, seed: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var frame_count := int(RATE * seconds)
	var overlap := int(0.65 * RATE)
	var samples := PackedFloat32Array()
	samples.resize(frame_count + overlap)
	var low := 0.0
	var slow := 0.0
	var hit := 0.0
	var tone := 0.0
	var decay := exp(-1.0 / (acoustic.z * RATE))
	var phase := rng.randf_range(0.0, TAU)
	for frame in samples.size():
		var white := rng.randf_range(-1.0, 1.0)
		low += (white - low) * (0.13 + acoustic.y * 0.17)
		slow += (low - slow) * 0.019
		if rng.randf() < acoustic.x / RATE:
			hit += rng.randf_range(0.10, 0.78)
			tone = rng.randf_range(0.42, 0.92)
		phase += tone
		hit *= decay
		var drips := hit * (0.56 * (white - low) + 0.25 * sin(phase))
		samples[frame] = (low - slow) * (0.32 - acoustic.y * 0.15) + white * (0.035 + acoustic.y * 0.023) + drips
	for frame in overlap:
		samples[frame] = lerpf(samples[frame_count + frame], samples[frame],
			smoothstep(0.0, float(overlap), float(frame)))
	samples.resize(frame_count)
	return samples


func _thunder(seconds: float, near: float, seed: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var samples := PackedFloat32Array()
	samples.resize(int(RATE * seconds))
	var bass := 0.0
	var mid := 0.0
	var detail := 0.0
	var phase := rng.randf_range(0.0, TAU)
	var echo := rng.randf_range(0.53, 1.42)
	var pulse := rng.randf_range(3.0, 5.2)
	var resonance := rng.randf_range(59.0, 95.0)
	for frame in samples.size():
		var time := float(frame) / RATE
		var white := rng.randf_range(-1.0, 1.0)
		detail += (white - detail) * 0.29
		mid += (white - mid) * 0.031
		bass += (white - bass) * 0.008
		phase += TAU * (resonance - 21.0 * smoothstep(0.0, seconds, time)) / RATE
		var gust := 0.67 + 0.33 * sin(time * pulse + sin(time * 1.8)) * sin(time * 1.6)
		var roll := (exp(-time * 0.53) + 0.45 * smoothstep(echo, echo + 0.23, time)
			* exp(-maxf(0.0, time - echo) * 0.78)) * gust
		var crack := near * exp(-time * 13.0) * (mid * 1.8 + detail * 0.37)
		var fade := smoothstep(0.0, lerpf(0.28, 0.018, near), time) * (1.0 - smoothstep(seconds - 1.6, seconds, time))
		samples[frame] = (roll * (bass * 1.8 + mid * 0.44 + sin(phase) * 0.034) + crack) * fade
	return samples


func _write(name_on_disk: String, first: PackedFloat32Array, second: PackedFloat32Array, max_peak: float) -> Error:
	var peak := 0.001
	for value in first:
		peak = maxf(peak, absf(value))
	for value in second:
		peak = maxf(peak, absf(value))
	var channels := 1 if second.is_empty() else 2
	var gain := max_peak / peak * 32767.0
	var pcm := PackedByteArray()
	pcm.resize(first.size() * 2 * channels)
	for frame in first.size():
		pcm.encode_s16(frame * 2 * channels, roundi(first[frame] * gain))
		if channels == 2:
			pcm.encode_s16(frame * 4 + 2, roundi(second[frame] * gain))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = channels == 2
	stream.data = pcm
	var error := stream.save_to_wav(OUT + name_on_disk + ".wav")
	print(name_on_disk, " (", channels, " ch) ", error_string(error))
	return error
