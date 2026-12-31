"""Synthesize the original defender sound effects used by Immune Defense."""

import math
import os
import random
import struct
import wave


RATE = 44100
OUTPUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "art", "sounds")


def low_pass(samples, cutoff):
    alpha = 1.0 - math.exp(-math.tau * cutoff / RATE)
    value = 0.0
    result = []
    for sample in samples:
        value += alpha * (sample - value)
        result.append(value)
    return result


def band_pass(samples, low, high):
    return [a - b for a, b in zip(low_pass(samples, high), low_pass(samples, low))]


def noise(rng, count):
    return [rng.uniform(-1.0, 1.0) for _ in range(count)]


def laser():
    count = int(RATE * 0.22)
    result = []
    phase = 0.0
    for i in range(count):
        t = i / count
        phase += math.tau * (2200.0 * (220.0 / 2200.0) ** t) / RATE
        tone = math.sin(phase) + 0.35 * math.copysign(1.0, math.sin(phase * 1.01)) + 0.25 * math.sin(phase * 2.0)
        attack = min(1.0, i / (RATE * 0.003))
        result.append(tone * attack * (1.0 - t) ** 1.6)
    return result


def chew():
    rng = random.Random(7)
    result = [0.0] * int(RATE * 0.55)
    for start, strength in ((0.0, 1.0), (0.18, 0.85), (0.36, 0.95)):
        count = int(RATE * 0.15)
        wet = band_pass(noise(rng, count), 250.0, 1400.0)
        phase = 0.0
        for i in range(count):
            t = i / count
            phase += math.tau * (190.0 - 110.0 * t) / RATE
            envelope = min(1.0, i / (RATE * 0.008)) * (1.0 - t) ** 2
            # The wobble gives each bite a wet, squelching texture.
            squelch = 0.6 + 0.4 * math.sin(math.tau * 34.0 * i / RATE)
            result[int(RATE * start) + i] += strength * envelope * (1.8 * wet[i] * squelch + 0.55 * math.sin(phase))
    return result


def snow_step():
    rng = random.Random(23)
    count = int(RATE * 0.42)
    crunch = band_pass(noise(rng, count), 1100.0, 6500.0)
    body = low_pass(noise(rng, count), 260.0)
    result = []
    grain = 0.0
    next_grain = 0
    for i in range(count):
        t = i / RATE
        if i >= next_grain:
            grain = rng.random() ** 3
            next_grain = i + rng.randint(int(RATE * 0.002), int(RATE * 0.009))
        # Heel strike followed by the softer roll onto the toe.
        heel = math.exp(-((t - 0.06) / 0.045) ** 2)
        toe = 0.75 * math.exp(-((t - 0.23) / 0.075) ** 2)
        fade = min(1.0, i / (RATE * 0.005), (count - i) / (RATE * 0.03))
        result.append(fade * ((heel + toe) * grain * 2.6 * crunch[i] + heel * 1.4 * body[i]))
    return result


def save(name, samples):
    peak = max(abs(sample) for sample in samples)
    with wave.open(os.path.join(OUTPUT, name + ".wav"), "wb") as output:
        output.setnchannels(1)
        output.setsampwidth(2)
        output.setframerate(RATE)
        output.writeframes(b"".join(struct.pack("<h", int(sample / peak * 0.8 * 32767)) for sample in samples))


if __name__ == "__main__":
    os.makedirs(OUTPUT, exist_ok=True)
    save("laser", laser())
    save("chew", chew())
    save("snow_step", snow_step())
