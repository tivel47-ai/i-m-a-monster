"""Build Mission 1 civilian weapon WAVs with NumPy and verified Living Village recordings."""

from pathlib import Path
import wave

import numpy as np


RATE = 48_000
ROOT = Path(__file__).resolve().parents[1] / "assets/audio/local"
OUTPUT = ROOT / "combat/civilians"
SWINGS = {
    "pitchfork": (0.16, 750, 4900, 0.47, 1820),
    "axe": (0.23, 330, 2750, 0.58, 1130),
    "torch": (0.20, 480, 2450, 0.51, 0),
    "hammer": (0.26, 205, 1640, 0.64, 710),
    "club": (0.14, 420, 2720, 0.44, 0),
}
# Duration, contact band, impact resonances, audible rebound.
IMPACTS = {
    "pitchfork": (0.19, (650, 4400), [(210, .035, .38), (1030, .022, .11), (2210, .016, .09)], .050),
    "axe": (0.23, (520, 3800), [(155, .045, .62), (468, .025, .20), (1420, .018, .14)], .047),
    "torch": (0.18, (160, 1850), [(177, .029, .54), (356, .021, .10)], .021),
    "hammer": (0.25, (240, 2570), [(122, .051, .79), (312, .035, .31), (845, .025, .12)], .059),
    "club": (0.17, (370, 2840), [(239, .033, .48), (658, .021, .21), (1011, .014, .09)], .029),
    "sling": (0.16, (580, 3890), [(215, .030, .45), (765, .018, .16), (1650, .011, .09)], .027),
    "bow": (0.18, (730, 3950), [(280, .026, .34), (942, .030, .19), (1795, .021, .08)], .035),
    "sling_obstacle": (0.24, (1150, 7000), [(924, .040, .36), (1611, .024, .22), (3365, .015, .15)], .052),
    "bow_obstacle": (0.22, (520, 4800), [(437, .044, .48), (1184, .034, .23), (1972, .023, .11)], .033),
}


def timeline(seconds):
    return np.arange(round(RATE * seconds)) / RATE


def bandpass(samples, low, high):
    frequencies = np.fft.rfftfreq(samples.size, d=1.0 / RATE)
    upper = 1.0 / (1.0 + (frequencies / high) ** 6)
    lower = frequencies**4 / (low**4 + frequencies**4)
    return np.fft.irfft(np.fft.rfft(samples) * upper * lower, n=samples.size)


def noise(rng, t, low, high):
    # Independent padding avoids a periodic boundary in short noise bursts.
    pad = 1024
    colored = bandpass(rng.standard_normal(t.size + pad * 2), low, high)[pad:-pad]
    return colored / max(np.std(colored), 0.0001)


def pulse(t, at, rise, fall):
    x = np.maximum(t - at, 0)
    return (1 - np.exp(-x / rise)) * np.exp(-x / fall)


def bump(t, at, width):
    return np.exp(-0.5 * ((t - at) / width) ** 2)


def modes(t, at, components, tuning):
    x = np.maximum(t - at, 0)
    wave_sum = np.zeros_like(t)
    for frequency, decay, gain in components:
        wave_sum += gain * np.sin(2 * np.pi * frequency * tuning * x) * np.exp(-x / decay)
    return wave_sum * (1 - np.exp(-x / 0.0008))


def swing(kind, rng, fire):
    duration, low, high, apex, ring = SWINGS[kind]
    t = timeline(duration)
    center = duration * (apex + rng.uniform(-.035, .035))
    width = duration * rng.uniform(.136, .175)
    air = noise(rng, t, low, high) * bump(t, center, width)
    air = .31 * air + .16 * noise(rng, t, low * .46, high * .48) * bump(t, center - .014, width * .87)
    air += .065 * noise(rng, t, 760, 2780) * pulse(t, .008, .004, .013)
    if ring:
        air += modes(t, center - .012, [(ring, .019, .053), (ring * 1.71, .011, .033)], rng.uniform(.91, 1.09))
    if kind == "torch":
        start = int(RATE * rng.uniform(2.5, 5.0))
        crunch = fire[start:start + t.size]
        air += .15 * crunch / max(np.std(crunch), .0001) * bump(t, center + .011, width * .88)
    return air


def impact(kind, rng, tissue):
    duration, (low, high), partials, rebound = IMPACTS[kind]
    t = timeline(duration)
    at = rng.uniform(.002, .005)
    tuning = rng.uniform(.93, 1.07)
    crack = noise(rng, t, low * tuning, high * tuning)
    tail = noise(rng, t, 160, 1300 if "obstacle" not in kind else 3100)
    sound = .44 * crack * pulse(t, at, .0011, .011)
    sound += .23 * tail * pulse(t, at + .002, .0026, .025)
    sound += modes(t, at, partials, tuning)
    sound += .105 * crack * pulse(t, at + rebound * tuning, .001, .011)
    if kind == "sling_obstacle":
        sound += .095 * crack * pulse(t, .088 * tuning, .00075, .009)
    if kind in ("pitchfork", "axe", "bow"):
        sound += .11 * noise(rng, t, 1300, 5100) * pulse(t, .012, .0014, .009)
    if not kind.endswith("_obstacle"):
        sound[:tissue.size] += (0.28 if kind in ("axe", "hammer", "torch") else 0.18) * tissue
    return sound


def ranged(kind, rng):
    if kind == "sling_wind":
        t = timeline(.46)
        cloth = noise(rng, t, 430, 4300)
        air = noise(rng, t, 185, 1620)
        shift = rng.uniform(-.013, .015)
        return .13 * cloth * pulse(t, .007, .004, .025) + (
            .32 * cloth + .21 * air
        ) * (.44 * bump(t, .115 + shift, .034) + .71 * bump(t, .258 + shift, .041)
             + bump(t, .385 + shift, .032))
    if kind == "bow_draw":
        t = timeline(.51)
        slide = noise(rng, t, 680, 4700)
        fibers = noise(rng, t, 300, 1940)
        tune = rng.uniform(.90, 1.10)
        draw = .21 * slide * pulse(t, .009, .006, .027)
        for at, gain in [(0.112, .13), (.188, .17), (.257, .24), (.344, .18)]:
            draw += gain * fibers * pulse(t, at * tune, .006, .023)
            draw += modes(t, at * tune, [(367, .019, gain * .5), (761, .014, gain * .32)], tune)
        return draw
    if kind == "sling_release":
        t = timeline(.16)
        return (.49 * noise(rng, t, 1080, 6380) * pulse(t, .013, .0007, .009)
                + .36 * noise(rng, t, 270, 2920) * bump(t, .020, .011)
                + modes(t, .012, [(307, .023, .12), (1078, .013, .06)], rng.uniform(.92, 1.08)))
    t = timeline(.22)
    tune = rng.uniform(.91, 1.09)
    string = [(178, .060, .42), (358, .039, .24), (539, .030, .18), (734, .023, .17),
              (920, .019, .12), (1303, .014, .09)]
    return (modes(t, .004, string, tune)
            + .31 * noise(rng, t, 670, 5840) * pulse(t, .003, .0013, .013)
            + .16 * noise(rng, t, 440, 2700) * bump(t, .020, .009))


def read_recording(path):
    with wave.open(str(path), "rb") as recording:
        assert (recording.getframerate(), recording.getsampwidth(), recording.getnchannels()) == (RATE, 2, 1)
        return np.frombuffer(recording.readframes(recording.getnframes()), dtype="<i2") / 32768.0


def tissue_layer(index):
    samples = read_recording(ROOT / f"combat/impacts/combat_flesh_impact_{index:02}.wav")
    filtered = bandpass(samples, 170, 2740)
    transient = np.argmax(np.abs(filtered[:int(.16 * RATE)]))
    lead = int(.011 * RATE)
    start = max(0, transient - lead)
    chunk = filtered[start:start + int(.119 * RATE)].copy()
    t = timeline(.119)
    chunk *= np.minimum(1.0, t / .005) * np.exp(-np.maximum(t - .036, 0) / .020)
    chunk /= np.max(np.abs(chunk))
    return chunk


def fire_loop(fire):
    start, length, blend = (int(seconds * RATE) for seconds in (9.2, 8.4, 0.65))
    segment = fire[start:start + length + blend]
    loop = segment[blend:].copy()
    crossfade = .5 - .5 * np.cos(np.pi * np.linspace(0, 1, blend))
    loop[-blend:] = loop[-blend:] * (1 - crossfade) + segment[:blend] * crossfade
    # Reduce isolated fireplace pops before setting the level of the small flame.
    return np.tanh(loop / .018)


def save(name, variant, samples, peak_db, loop=False):
    if not loop:
        samples[:48] *= np.linspace(0.0, 1.0, 48)
        samples[-672:] *= np.linspace(1.0, 0.0, 672)
    samples -= np.mean(samples)
    if not loop:
        samples[[0, -1]] = 0.0
    samples *= 10 ** (peak_db / 20) / np.max(np.abs(samples))
    path = OUTPUT / f"{name}_{variant:02}.wav"
    with wave.open(str(path), "wb") as recording:
        recording.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        recording.writeframes(np.rint(samples * 32767).astype("<i2").tobytes())


def main():
    fire = bandpass(read_recording(ROOT / "environment/buildings/env_fire_loop_01.wav"), 380, 4800)
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for variant in (1, 2):
        rng = np.random.default_rng(42870 + variant)
        tissue = tissue_layer(1 if variant == 1 else 3)
        for kind in SWINGS:
            save(f"{kind}_swing", variant, swing(kind, rng, fire), -11)
        for kind in IMPACTS:
            name = kind if kind.endswith("_obstacle") else f"{kind}_impact"
            save(name, variant, impact(kind, rng, tissue), -9.5)
        for kind in ("sling_wind", "sling_release", "bow_draw", "bow_release"):
            save(kind, variant, ranged(kind, rng), -12 if kind in ("sling_wind", "bow_draw") else -9)
    save("torch_loop", 1, fire_loop(fire), -14, loop=True)


if __name__ == "__main__":
    main()
