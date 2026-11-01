"""Approved 80 BPM street theme. Reproduce with python tools/compose_calm_music.py."""
from pathlib import Path
import math
import subprocess
import tempfile

import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
BPM = 80
BEAT = 60 / BPM
BARS = 32
N = int(BARS * 4 * BEAT * SR)
RNG = np.random.default_rng(2026110104)
mix = np.zeros((N, 2), dtype=np.float32)
room = np.zeros_like(mix)


def hz(note):
    return 440 * 2 ** ((note - 69) / 12)


def lp(x, cutoff):
    return signal.sosfilt(signal.butter(2, cutoff, fs=SR, output="sos"), x).astype(np.float32)


def env(t, hold, attack, release):
    # A real note-off envelope, rather than two voices running independent phrases.
    a = np.minimum(t / attack, 1)
    r = np.clip((hold + release - t) / release, 0, 1)
    return a * r


def add(x, beat, gain, pan=0, send=.1):
    offset = int(round(beat * BEAT * SR))
    length = min(len(x), N - offset)
    if length <= 0:
        return
    stereo = x[:length, None] * np.array([math.cos((pan + 1) * math.pi / 4), math.sin((pan + 1) * math.pi / 4)], dtype=np.float32)
    mix[offset:offset + length] += stereo * gain
    room[offset:offset + length] += stereo * gain * send


def electric_piano(note, beats, lead=False):
    hold = beats * BEAT
    t = np.arange(int((hold + .4) * SR), dtype=np.float32) / SR
    phase = 2 * np.pi * hz(note) * t
    # Rounded tine and body, low modulation index, no tremolo or rhythmic echo.
    body = np.sin(phase + .36 * np.exp(-t * 3) * np.sin(phase * 2))
    body += .10 * np.sin(phase * 2) * np.exp(-t * 2.7)
    body += .035 * np.sin(phase * 3) * np.exp(-t * 5)
    decay = np.exp(-t / (2.4 if lead else 3.4))
    return lp(body * decay * env(t, hold, .018 if lead else .11, .4), 2300 if lead else 1500)


def bass(note):
    hold = 3.55 * BEAT
    t = np.arange(int((hold + .22) * SR), dtype=np.float32) / SR
    p = 2 * np.pi * hz(note) * t
    x = np.sin(p) + .17 * np.sin(p * 2)
    return x * env(t, hold, .045, .22) * np.exp(-t / 5)


def drum_samples():
    t = np.arange(int(.36 * SR)) / SR
    phase = 2 * np.pi * (47 * t + 32 * .022 * (1 - np.exp(-t / .022)))
    kick = np.sin(phase) * np.exp(-t * 15) * np.minimum(t * 1600, 1)
    t = np.arange(int(.20 * SR)) / SR
    noise = RNG.normal(size=len(t))
    brush = signal.sosfilt(signal.butter(2, [1400, 6800], btype="bandpass", fs=SR, output="sos"), noise)
    brush = brush * np.exp(-t * 32) * np.minimum(t * 900, 1) * .23
    brush += np.sin(2 * np.pi * 195 * t) * np.exp(-t * 45) * .14
    t = np.arange(int(.07 * SR)) / SR
    tick = signal.sosfilt(signal.butter(2, [4800, 10000], btype="bandpass", fs=SR, output="sos"), RNG.normal(size=len(t)))
    tick *= np.exp(-t * 85) * np.minimum(t * 2500, 1) * .09
    return [x.astype(np.float32) for x in (kick, brush, tick)]


# Root bass, warm middle-register voicing; two bars per chord, one common clock.
CHORDS = [
    (42, [54, 57, 61, 68]),
    (38, [54, 57, 61, 64]),
    (45, [52, 56, 59, 61]),
    (40, [56, 59, 64, 66]),
]

# A single monophonic theme. All attacks land on quarter notes; rests matter.
# (beat within the eight-bar phrase, MIDI note, duration in beats)
THEMES = [
    [(0, 66, 1.45), (2, 69, 1.4), (4, 68, 1.4), (6, 66, 1.4),
     (8, 64, 2.5), (12, 61, 2.5), (16, 64, 1.4), (18, 68, 1.4),
     (20, 69, 2.4), (24, 68, 1.4), (26, 66, 1.4), (28, 64, 2.4)],
    [(0, 66, 2.4), (4, 69, 1.4), (6, 73, 1.4), (8, 69, 2.4),
     (12, 68, 2.4), (16, 64, 1.4), (18, 68, 1.4), (20, 71, 2.4),
     (24, 68, 2.4), (28, 66, 2.4)],
    [(0, 73, 2.4), (4, 69, 2.4), (8, 68, 1.4), (10, 66, 1.4),
     (12, 64, 2.4), (16, 68, 2.4), (20, 64, 2.4),
     (24, 66, 1.4), (26, 68, 1.4), (28, 64, 2.4)],
    [(0, 66, 1.4), (2, 69, 1.4), (4, 68, 2.4), (8, 64, 2.4),
     (12, 61, 2.4), (16, 64, 2.4), (20, 68, 2.4), (24, 66, 2.4),
     (28, 64, 2.4)],
]


def compose():
    kick, brush, tick = drum_samples()
    for bar in range(BARS):
        root, chord = CHORDS[(bar // 2) % 4]
        start = bar * 4
        # One bass onset per bar, no competing sixteenth-note motor.
        add(bass(root), start, .135, send=.015)
        # Chords are a sustained bed, attacked only every two bars.
        if bar % 2 == 0:
            for i, note in enumerate(chord):
                add(electric_piano(note, 7.6), start, .037, -.28 + i * .18, .27)
        # Plain, invariant backbeat. No swing, fills, rolls, or faster arpeggio.
        level = .70 if bar < 2 or bar >= 30 else 1.0
        for p in [0, 2]:
            add(kick, start + p, .19 * level, send=.01)
        for p in [1, 3]:
            add(brush, start + p, .105 * level, .06, .12)
        for p in [0, 1, 2, 3]:
            add(tick, start + p, .072 * level, -.18, .04)
    for phrase, notes in enumerate(THEMES):
        for beat, note, length in notes:
            add(electric_piano(note, length, lead=True), phrase * 32 + beat,
                .086 if phrase != 2 else .091, .04, .19)
    # Short diffuse reverb, not tempo delays that create a second apparent rhythm.
    for channel in range(2):
        impulse = np.zeros(int(.72 * SR), dtype=np.float32)
        for i in range(100):
            seconds = .027 + RNG.uniform(0, .65)
            impulse[int(seconds * SR)] += RNG.choice([-1, 1]) * np.exp(-seconds * 5.8) * .045
        reverb = signal.fftconvolve(room[:, channel], impulse)
        mix[:, channel] += reverb[:N]
    for channel in range(2):
        mix[:, channel] = signal.sosfilt(signal.butter(2, 32, btype="highpass", fs=SR, output="sos"), mix[:, channel])
    rms = float(np.sqrt(np.mean(mix * mix)))
    gain = min(.10 / rms, .75 / float(np.max(np.abs(mix))))
    mix[:] *= gain
    fade_in = int(.30 * SR)
    fade_out = int(2.5 * SR)
    mix[:fade_in] *= np.linspace(0, 1, fade_in, dtype=np.float32)[:, None]
    mix[-fade_out:] *= np.linspace(1, 0, fade_out, dtype=np.float32)[:, None]
    destination = Path(__file__).resolve().parents[1] / "assets" / "audio" / "district_calm.ogg"
    with tempfile.TemporaryDirectory(prefix="neon-audition-") as temporary:
        pcm = Path(temporary) / "preview.wav"
        wavfile.write(pcm, SR, mix)
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(pcm),
                        "-c:a", "libvorbis", "-q:a", "6",
                        "-metadata", "title=霓虹慢行 · 街区主界面",
                        "-metadata", "artist=Neon District Original Score",
                        "-metadata", "comment=80 BPM / 4-4 / one tempo / original local composition",
                        str(destination)], check=True)
    print(f"Duration: {N/SR:.1f}s; BPM: {BPM}; peak: {20*np.log10(np.max(np.abs(mix))):.2f} dBFS", flush=True)
    print(destination, flush=True)


if __name__ == "__main__":
    compose()
