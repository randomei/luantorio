"""Reproduce the original machine-specific turbine loop with FFmpeg."""

from math import cos, sin, tau
import random
import struct
import subprocess


def build_sound(destination):
    seconds, samplerate = 3, 22050
    size = seconds * samplerate
    rng = random.Random(71)
    noise = [(rng.uniform(-1, 1), rng.randrange(26, 220)) for _ in range(35)]
    samples = []
    for i in range(size):
        phase = tau * i / size
        whirr = (.20 * sin(phase * 153) + .11 * sin(phase * 306) + .055 * sin(phase * 459))
        fan = (.65 + .22 * sin(phase * 18) + .09 * cos(phase * 27))
        rumble = sum(amp * cos(phase * freq) / (20 + freq) for amp, freq in noise)
        samples.append(round(27000 * (fan * whirr + rumble)))
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "s16le", "-ar",
                    str(samplerate), "-ac", "1", "-i", "-", "-c:a", "libvorbis", "-q:a", "3", "-fflags", "+bitexact",
                    str(destination)],
                   input=struct.pack(f"<{size}h", *samples), check=True)
