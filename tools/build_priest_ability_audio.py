"""Rebuild the two original IDEA-004 cues using only the Python standard library."""

from array import array
from hashlib import sha256
from math import cos, exp, log10, pi, sin, sqrt, tau
from pathlib import Path
from random import Random
from sys import byteorder
import wave


RATE = 48_000
OUTPUT = Path(__file__).resolve().parents[1] / "assets/audio/local/abilities/priest"


def swell(seconds, rise, hold, decay):
    if seconds <= 0.0:
        return 0.0
    attack = 0.5 - 0.5 * cos(pi * min(seconds / rise, 1.0))
    return attack * exp(-max(seconds - rise - hold, 0.0) / decay)


def filtered_air(length, seed, center, quality):
    """Excite a band-pass with noise and roll off the high edge a second time."""
    random = Random(seed)
    omega = tau * center / RATE
    alpha = sin(omega) / (2 * quality)
    feed = alpha / (1 + alpha)
    feedback_1 = 2 * cos(omega) / (1 + alpha)
    feedback_2 = (alpha - 1) / (1 + alpha)
    smoothing = 1.0 - exp(-tau * center * 1.7 / RATE)
    input_1 = input_2 = output_1 = output_2 = smoothed = 0.0
    samples = []
    for _ in range(length):
        white_noise = random.uniform(-1.0, 1.0)
        filtered = feed * (white_noise - input_2) + feedback_1 * output_1 + feedback_2 * output_2
        input_2, input_1 = input_1, white_noise
        output_2, output_1 = output_1, filtered
        smoothed += smoothing * (filtered - smoothed)
        samples.append(smoothed)
    rms = sqrt(sum(value * value for value in samples) / length)
    return [value / rms for value in samples]


def layer_air(seconds, seed, layers):
    # Each layer has a filter centre, Q, gain, entrance, rise, hold, and decay.
    mix = [0.0] * len(seconds)
    for layer, (center, quality, gain, entrance, rise, hold, decay) in enumerate(layers):
        samples = filtered_air(len(seconds), seed + layer * 17, center, quality)
        for index in range(round(entrance * RATE), len(seconds)):
            mix[index] += gain * samples[index] * swell(seconds[index] - entrance, rise, hold, decay)
    return mix


def chapel_reflections(samples, taps):
    reflected = samples.copy()
    for delay, weight in taps:
        offset = round(RATE * delay)
        softened = 0.0
        for index in range(offset, len(samples)):
            softened += 0.13 * (samples[index - offset] - softened)
            reflected[index] += softened * weight
    return reflected


def light_grains(length, seed, count, start, spread, low_hz, high_hz, grain_duration):
    """Make one coherent flash out of short, overlapping, drifting partials."""
    random = Random(seed)
    light = [0.0] * length
    for _ in range(count):
        begin = start + spread * random.triangular(0.0, 1.0, 0.16)
        first = round(begin * RATE)
        seconds = grain_duration * random.uniform(0.64, 1.36)
        frequency = low_hz * (high_hz / low_hz) ** random.random()
        glide = frequency * random.uniform(-0.15, -0.035) / seconds
        phase = random.uniform(0.0, tau)
        gain = random.uniform(0.44, 1.0) * (low_hz / frequency) ** 0.48
        for index in range(first, min(length, first + round(seconds * RATE))):
            elapsed = (index - first) / RATE
            envelope = sin(pi * elapsed / seconds) ** 2
            angle = phase + tau * elapsed * (frequency + 0.5 * glide * elapsed)
            light[index] += gain * envelope * sin(angle)
    return light


def descending_pressure(seconds):
    # A short, smooth low-frequency descent adds force to the middle of the flash.
    descent = []
    phase = 0.0
    for time in seconds:
        age = max(time - 0.148, 0.0)
        phase += tau * (91.0 + 112.0 * exp(-age / 0.093)) / RATE
        descent.append(swell(age, 0.104, 0.025, 0.100) * (sin(phase) + 0.24 * sin(phase * 2.0)))
    return descent


def detection(seconds):
    air = layer_air(seconds, 67119, (
        (412, 1.30, 0.20, 0.000, 0.057, 0.020, 0.072),
        (830, 1.10, 0.17, 0.002, 0.053, 0.031, 0.083),
        (1580, 0.91, 0.094, 0.005, 0.042, 0.011, 0.078),
        (2370, 1.10, 0.046, 0.031, 0.034, 0.020, 0.071),
    ))
    flash = light_grains(len(seconds), 14467, 45, 0.020, 0.120, 690, 3330, 0.111)
    dry = [breath + 0.28 * gleam for breath, gleam in zip(air, flash)]
    return chapel_reflections(
        dry, ((0.029, 0.16), (0.044, -0.12), (0.061, 0.14), (0.082, 0.11),
              (0.112, -0.105), (0.146, 0.092), (0.179, 0.077), (0.219, -0.051), (0.258, 0.038)),
    )


def maledictum(seconds):
    air = layer_air(seconds, 83741, (
        (124, 1.20, 0.31, 0.000, 0.224, 0.035, 0.131),
        (223, 1.60, 0.22, 0.014, 0.212, 0.062, 0.175),
        (489, 1.55, 0.24, 0.058, 0.178, 0.081, 0.220),
        (783, 1.35, 0.15, 0.100, 0.146, 0.075, 0.197),
        (1680, 1.05, 0.092, 0.150, 0.088, 0.034, 0.155),
        (3100, 1.20, 0.050, 0.179, 0.080, 0.017, 0.128),
    ))
    # The light approaches as a diffuse sweep, then a wider and brighter flash blooms.
    approach = light_grains(len(seconds), 70971, 37, 0.006, 0.170, 390, 1680, 0.126)
    flash = light_grains(len(seconds), 36297, 81, 0.185, 0.242, 590, 3970, 0.172)
    motes = light_grains(len(seconds), 61657, 34, 0.388, 0.322, 1060, 3570, 0.152)
    pressure = descending_pressure(seconds)
    dry = [breath + 0.11 * descent + 0.34 * burst + 0.13 * glow + 0.58 * weight
           for breath, descent, burst, glow, weight in zip(air, approach, flash, motes, pressure)]
    return chapel_reflections(
        dry, ((0.031, 0.19), (0.051, -0.18), (0.075, 0.17), (0.099, 0.145),
              (0.129, -0.13), (0.154, 0.12), (0.184, 0.105), (0.215, -0.095),
              (0.247, 0.086), (0.279, 0.077), (0.322, -0.065), (0.372, 0.057),
              (0.418, 0.046), (0.476, -0.036), (0.528, 0.028)),
    )


def write_cue(filename, duration, design, ceiling_db):
    length = round(duration * RATE)
    samples = design([index / RATE for index in range(length)])
    dc = 0.0
    dc_speed = 1.0 - exp(-tau * 65.0 / RATE)
    tail_samples = round(RATE * min(0.22, duration * 0.25))
    for index, value in enumerate(samples):
        dc += dc_speed * (value - dc)
        tail_position = min(1.0, (length - 1 - index) / tail_samples)
        samples[index] = (value - dc) * (0.5 - 0.5 * cos(pi * tail_position))
    gain = 32767 * 10 ** (ceiling_db / 20) / max(map(abs, samples))
    pcm = array("h", (round(value * gain) for value in samples))
    peak = 20 * log10(max(map(abs, pcm)) / 32767)
    rms = 20 * log10(sqrt(sum(value * value for value in pcm) / length) / 32767)
    if byteorder == "big":
        pcm.byteswap()
    path = OUTPUT / filename
    with wave.open(str(path), "wb") as file:
        file.setparams((1, 2, RATE, length, "NONE", "not compressed"))
        file.writeframes(pcm.tobytes())
    print(f"{filename}: {duration:.3f} s, peak {peak:.2f} dBFS, RMS {rms:.2f} dBFS, "
          f"SHA-256 {sha256(path.read_bytes()).hexdigest()}")


if __name__ == "__main__":
    OUTPUT.mkdir(parents=True, exist_ok=True)
    write_cue("priest_corruption_detected_01.wav", 0.420, detection, -10.6)
    write_cue("priest_maledictum_succeeded_01.wav", 1.220, maledictum, -9.3)
