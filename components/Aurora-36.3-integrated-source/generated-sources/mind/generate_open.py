#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Original AurviOS opening UI sound: a single unpitched, soft air gesture.

Pure integer synthesis; no audio inputs, samples, dependencies or networking.
A seed-based noise source and variable low-pass filters create one diffuse
sweep. A smooth onset and decay leave a silent tail. Stable PCM across Python
platforms. The WAV format (not the sound) matches the existing interface.
"""
import argparse
from pathlib import Path
import struct
import wave

RATE = 44_100
FRAMES = 48_510
ATTACK = 2205       # 50 ms
HOLD = 1323         # 30 ms
ACTIVE = 18_522     # 420 ms, with silent tail
PEAK = 7000         # -13.41 dBFS, before existing playback volume
MASK = 0xffffffff
Q = 1 << 20

def smoothstep(i, n):
    """Integer smoothstep in Q20, from zero to one, including both endpoints."""
    if i <= 0: return 0
    if i >= n: return Q
    t = (i * Q) // n
    return (t * t * (3 * Q - 2 * t)) // (Q * Q)

def synth():
    seed = 0x41555256
    low, mid, slow = 0, 0, 0
    pcm = []
    for i in range(ACTIVE):
        seed ^= (seed << 13) & MASK
        seed ^= seed >> 17
        seed ^= (seed << 5) & MASK
        noise = ((seed >> 8) & 0xffff) - 32768
        # Mid-band noise: variable speed produces a gentle brightening
        # then settles. No oscillator, note, chord, melody or reverb sample.
        sweep = smoothstep(i, ACTIVE - 1)
        rising = (4 * sweep * (Q - sweep)) // Q
        coeff = 96 + (154 * rising) // Q
        low += ((noise - low) * coeff) // 1024
        mid += ((low - mid) * 240) // 1024
        slow += ((mid - slow) * 36) // 1024
        filtered = mid - slow
        attack = smoothstep(i, ATTACK)
        decay = Q - smoothstep(i - ATTACK - HOLD, ACTIVE - 1 - ATTACK - HOLD)
        # Square the decay to avoid an abruptly cut tail.
        envelope = (((attack * decay) // Q) * decay) // Q
        pcm.append((filtered * envelope) // Q)
    # Round symmetric scaling and force the fade endpoints/tail exactly zero.
    max_abs = max(map(abs, pcm))
    scaled = [((abs(v) * PEAK + max_abs // 2) // max_abs) * (-1 if v < 0 else 1) for v in pcm]
    scaled[0] = scaled[-1] = 0
    return scaled + [0] * (FRAMES - ACTIVE)

def main():
    p = argparse.ArgumentParser()
    p.add_argument("output", type=Path)
    out = p.parse_args().output
    samples = synth()
    with out.open("xb") as raw:
        with wave.open(raw, "wb") as wav:
            wav.setnchannels(1)
            wav.setsampwidth(2)
            wav.setframerate(RATE)
            wav.writeframes(struct.pack("<" + "h" * len(samples), *samples))

if __name__ == "__main__":
    main()
