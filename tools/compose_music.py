"""Original, deterministic Neon District score. Requires numpy, scipy and ffmpeg.

Render with: python tools/compose_music.py [track ...]
Only the final Ogg loops enter assets/audio; temporary PCM stays outside the repo.
"""
from __future__ import annotations

import argparse
import math
import shutil
import subprocess
import tempfile
from pathlib import Path

import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "audio"

# Each cue has its own orchestration, melody, groove, progression and development.
# The F#-A-C#-G# cell links the neighborhood's human warmth with its digital city.
SCORES = {
    "menu": dict(title="雨幕中的霓虹", bpm=88, bars=32, seed=101, mood="noir", drums=.66, pad=.65, keys=.78, lead=.62, arp=.40),
    "district_day": dict(title="街角开张", bpm=96, bars=48, seed=211, mood="warm", drums=.82, pad=.36, keys=1.0, lead=.50, arp=.23),
    "district_night": dict(title="午夜营业", bpm=84, bars=32, seed=307, mood="night", drums=.67, pad=.72, keys=.80, lead=.45, arp=.50),
    "residents": dict(title="万家微光", bpm=90, bars=32, seed=409, mood="human", drums=.53, pad=.40, keys=1.10, lead=.66, arp=.12),
    "contracts": dict(title="中间人专线", bpm=108, bars=40, seed=503, mood="mission", drums=.94, pad=.38, keys=.43, lead=.50, arp=.70),
    "market": dict(title="铬金交易", bpm=112, bars=40, seed=607, mood="chrome", drums=.91, pad=.32, keys=.58, lead=.44, arp=.64),
    "technology": dict(title="幽灵协议", bpm=104, bars=40, seed=709, mood="tech", drums=.72, pad=.65, keys=.43, lead=.43, arp=.91),
    "milestones": dict(title="城市的天际线", bpm=92, bars=32, seed=811, mood="hope", drums=.67, pad=.68, keys=.84, lead=.70, arp=.40),
    "boss": dict(title="红线戒备", bpm=132, bars=48, seed=907, mood="danger", drums=1.12, pad=.45, keys=.16, lead=.58, arp=.90),
}

# MIDI root, voiced major/minor extensions. No borrowed melody or sampled recordings.
MINOR = [(42, [54, 61, 64, 68, 73]), (38, [54, 57, 61, 64, 69]),
         (45, [56, 61, 64, 68, 71]), (40, [56, 59, 62, 66, 71]),
         (42, [57, 61, 64, 68, 73]), (38, [54, 57, 61, 66, 69]),
         (47, [54, 57, 61, 64, 69]), (37, [53, 59, 61, 65, 68])]
WARM = [(50, [57, 61, 66, 69, 73]), (45, [56, 61, 64, 68, 71]),
        (52, [56, 59, 62, 66, 71]), (42, [57, 61, 64, 68, 73]),
        (50, [54, 57, 61, 64, 69]), (45, [57, 61, 64, 68, 73]),
        (47, [54, 57, 61, 66, 69]), (49, [53, 59, 61, 65, 68])]
TECH = [(42, [54, 61, 66, 68, 73]), (42, [54, 57, 61, 64, 68]),
        (38, [54, 57, 61, 64, 69]), (40, [56, 59, 62, 66, 71]),
        (42, [54, 61, 64, 68, 73]), (45, [57, 61, 64, 68, 71]),
        (38, [54, 57, 61, 66, 69]), (37, [53, 59, 61, 65, 68])]


def freq(note):
    return 440 * 2 ** ((note - 69) / 12)


def lowpass(x, cutoff, order=2):
    return signal.sosfilt(signal.butter(order, cutoff, fs=SR, output="sos"), x).astype(np.float32)


def envelope(t, length, attack=.01, release=.15):
    return np.minimum(t / attack, 1) * np.minimum(np.maximum(length - t, 0) / release, 1)


def tone(note, beats, beat, kind, velocity=1.0):
    duration = beats * beat
    tail = {"rhodes": 1.4, "pluck": .9, "bell": 1.6, "lead": .4, "bass": .10}.get(kind, .4)
    t = np.arange(int((duration + tail) * SR), dtype=np.float32) / SR
    f = freq(note)
    phase = 2 * np.pi * f * t
    if kind == "rhodes":
        # Two tine/body FM pairs, velocity-sensitive attack, a little tremolo.
        bite = np.exp(-t * 4.0) * (1.1 + .4 * velocity)
        x = np.sin(phase + bite * np.sin(phase * 2)) * np.exp(-t / 1.3)
        x += .22 * np.sin(phase * 3 + .45 * np.sin(phase * 7)) * np.exp(-t * 3.5)
        x *= (1 - np.exp(-t * 160)) * (.94 + .06 * np.sin(2 * np.pi * 4.8 * t))
        x *= np.minimum(np.maximum(duration + tail - t, 0) / .55, 1)
    elif kind == "pluck":
        x = (np.sin(phase + 1.6 * np.exp(-t * 10) * np.sin(phase * 2))
             + .22 * np.sin(phase * 3) * np.exp(-t * 9))
        x *= (1 - np.exp(-t * 450)) * np.exp(-t / max(.14, duration * .48))
    elif kind == "bell":
        x = sum(a * np.sin(phase * r) * np.exp(-t * d)
                for a, r, d in [(1, 1, 2.2), (.40, 2.005, 3.8), (.18, 3.99, 6), (.08, 7.1, 9)])
        x *= 1 - np.exp(-t * 600)
    elif kind == "lead":
        vibrato = (f * .003 / 5.1) * np.sin(2 * np.pi * 5.1 * t) * np.minimum(t * 3, 1)
        p = phase + vibrato
        x = sum(np.sin(p * k + k * .015) / k ** 1.65 for k in range(1, 7))
        x = lowpass(x, min(6500, 1300 + f * 2))
        x *= envelope(t, duration + tail, .035, tail + .04)
        x *= np.minimum(np.maximum(duration + tail - t, 0) / tail, 1)
    elif kind == "bass":
        # Band-limited harmonics and fast-decaying upper partials; no buzzy saw aliasing.
        x = np.sin(phase) + .38 * np.sin(phase * 2)
        x += .25 * sum(np.sin(phase * k) / k for k in range(3, 10)) * np.exp(-t * 8)
        x = lowpass(np.tanh(x * 1.3), 900)
        x *= envelope(t, duration + tail, .008, .11)
    else:
        raise ValueError(kind)
    return np.asarray(x * velocity, dtype=np.float32)


def percussion(rng):
    def noise(length):
        return rng.normal(0, 1, int(length * SR)).astype(np.float32)
    t = np.arange(int(.65 * SR)) / SR
    kick = np.sin(2 * np.pi * (47 * t + 48 * .023 * (1 - np.exp(-t / .023))))
    kick *= (1 - np.exp(-t * 2200)) * np.exp(-t * 9)
    kick[:int(.012 * SR)] += noise(.012) * np.exp(-np.arange(int(.012 * SR)) / SR * 450) * .14
    t = np.arange(int(.32 * SR)) / SR
    n = noise(.32)
    snare = signal.sosfilt(signal.butter(2, [1000, 11000], btype="bandpass", fs=SR, output="sos"), n)
    snare = snare * np.exp(-t * 21) * .45 + np.sin(2 * np.pi * 185 * t) * np.exp(-t * 28) * .38
    snare *= np.minimum(t * 1500, 1)
    hats = []
    for duration in [.12, .4]:
        t = np.arange(int(duration * SR)) / SR
        metal = sum(np.sin(2 * np.pi * hz * t) for hz in [4313, 5721, 6839, 7991]) * .06
        n = signal.sosfilt(signal.butter(2, 6500, btype="highpass", fs=SR, output="sos"), noise(duration))
        hats.append((n * .26 + metal) * np.exp(-t / (.022 if duration < .2 else .09)) * np.minimum(t * 2500, 1))
    t = np.arange(int(.18 * SR)) / SR
    rim = (np.sin(2 * np.pi * 920 * t) + .35 * np.sin(2 * np.pi * 1643 * t)) * np.exp(-t * 70)
    t = np.arange(int(.24 * SR)) / SR
    shaker = signal.sosfilt(signal.butter(2, [4200, 14000], btype="bandpass", fs=SR, output="sos"), noise(.24))
    shaker *= np.sin(np.pi * np.minimum(t / .12, 1)) ** 2 * np.exp(-t * 19) * .20
    return [np.asarray(v, dtype=np.float32) for v in [kick, snare, *hats, rim * .5, shaker]]


class Session:
    def __init__(self, config):
        self.c = config
        self.beat = 60 / config["bpm"]
        self.length = int(round(config["bars"] * 4 * self.beat * SR))
        self.rng = np.random.default_rng(config["seed"])
        self.dry = np.zeros((self.length, 2), np.float32)
        self.send = np.zeros_like(self.dry)
        self.cache = {}

    def put(self, wave, at, gain, pan=0, wet=.15):
        start = int(round(at * self.beat * SR)) % self.length
        x = wave * gain
        stereo = x[:, None] * np.array([math.cos((pan + 1) * math.pi / 4), math.sin((pan + 1) * math.pi / 4)], np.float32)
        size = min(len(stereo), self.length)
        first = min(size, self.length - start)
        for buf, level in [(self.dry, 1), (self.send, wet)]:
            buf[start:start + first] += stereo[:first] * level
            if first < size:
                buf[:size - first] += stereo[first:size] * level

    def note(self, note, at, beats, kind, gain, pan=0, wet=.2):
        key = (note, round(beats, 4), kind)
        if key not in self.cache:
            self.cache[key] = tone(note, beats, self.beat, kind)
        self.put(self.cache[key], at, gain, pan, wet)

    def pads(self, chords):
        c = self.c
        # Continuous stereo oscillators with rounded chord changes, slow chorusing.
        pad = np.zeros_like(self.dry)
        for group in range(c["bars"] // 2):
            notes = chords[(group + (group // 8) * 2) % 8][1]
            duration = self.beat * 8
            t = np.arange(int((duration + .75) * SR), dtype=np.float32) / SR
            env = envelope(t, duration + .75, .8, .8)
            wave = np.zeros((len(t), 2), np.float32)
            for j, note in enumerate(notes):
                f = freq(note)
                for channel, sign in [(0, -1), (1, 1)]:
                    phase = 2 * np.pi * f * (1 + sign * .0013) * t
                    phase += .16 * np.sin(2 * np.pi * (.18 + j * .013) * t + j)
                    wave[:, channel] += (np.sin(phase) + .20 * np.sin(phase * 2) + .08 * np.sin(phase * 3)) * env / len(notes)
            start = int(round(group * 8 * self.beat * SR))
            first = min(len(t), self.length - start)
            pad[start:start + first] += wave[:first]
            if first < len(t):
                pad[:len(t) - first] += wave[first:]
        for ch in range(2):
            pad[:, ch] = lowpass(pad[:, ch], 3200)
        self.dry += pad * c["pad"] * .15
        self.send += pad * c["pad"] * .09

    def finish(self):
        beat = self.beat
        # Circular tempo delays and decorrelated room reflections retain reverb across loop seam.
        wet = self.send.copy()
        for delay, level in [(beat * .75, .27), (beat * 1.5, .15), (beat * 2.25, .07)]:
            wet += np.roll(self.send[:, ::-1], int(SR * delay), axis=0) * level
        for ch in range(2):
            impulse = np.zeros(int(SR * 2.2), np.float32)
            for i in range(90):
                seconds = .035 + self.rng.uniform(0, 2.05)
                impulse[int(seconds * SR)] += self.rng.choice([-1, 1]) * math.exp(-seconds * 2.7) * .10
            convolved = signal.fftconvolve(self.send[:, ch], impulse)
            wet[:, ch] += convolved[:self.length]
            tail = convolved[self.length:]
            wet[:len(tail), ch] += tail
        mix = self.dry + wet * .65
        for ch in range(2):
            mix[:, ch] = signal.sosfilt(signal.butter(2, 30, btype="highpass", fs=SR, output="sos"), mix[:, ch])
        mix = np.tanh(mix * 1.16) / 1.16
        # Conservative game-background master: about -20 dBFS RMS with transient headroom.
        rms = float(np.sqrt(np.mean(mix ** 2)))
        mix *= min(.105 / max(rms, 1e-8), .79 / max(float(np.abs(mix).max()), 1e-8))
        # Remove only boundary discontinuity; do not fade every musical phrase to silence.
        n = int(.008 * SR)
        edge = (mix[0] + mix[-1]) * .5
        w = np.linspace(0, 1, n, dtype=np.float32)[:, None]
        mix[:n] = edge * (1 - w) + mix[:n] * w
        mix[-n:] = mix[-n:] * (1 - w) + edge * w
        return mix


def render(name):
    c = SCORES[name]
    s = Session(c)
    rng = s.rng
    mood = c["mood"]
    chords = WARM if mood in ["warm", "human", "hope"] else TECH if mood in ["tech", "danger", "mission"] else MINOR
    s.pads(chords)
    drums = percussion(rng)
    motifs = {
        "noir": [78, 81, 85, 80, 76, 73, 76, 80],
        "warm": [73, 78, 80, 81, 85, 81, 80, 76],
        "night": [78, 76, 73, 80, 81, 80, 76, 73],
        "human": [69, 73, 78, 80, 81, 80, 76, 73],
        "mission": [66, 73, 76, 69, 68, 73, 71, 68],
        "chrome": [78, 81, 80, 73, 76, 80, 78, 73],
        "tech": [85, 80, 78, 73, 80, 83, 81, 76],
        "hope": [78, 81, 85, 88, 85, 83, 81, 80],
        "danger": [66, 66, 73, 76, 69, 68, 65, 68],
    }
    for bar in range(c["bars"]):
        at = bar * 4
        section = bar // 8
        phrase = bar % 8
        root, chord = chords[(bar // 2 + (bar // 16) * 2) % 8]
        root = root - 12 if root > 47 else root
        # Middle breakdown, then a fuller return; never an unchanging 4-bar drum loop.
        breakdown = section == 2 and phrase < 4
        density = .58 if breakdown else (.78 if section == 0 else 1.0)
        drum_gain = c["drums"] * density
        swing = .045 if mood in ["warm", "human", "chrome", "night"] else .012
        kicks = [0, 1.75, 2.5] if mood in ["warm", "human", "night", "noir"] else [0, 1, 2, 3] if mood in ["chrome", "danger"] else [0, 1.5, 2.75]
        if phrase % 4 == 3:
            kicks = kicks + [3.5]
        if breakdown:
            kicks = [0, 2.5]
        for p in kicks:
            s.put(drums[0], at + p, .31 * drum_gain * rng.uniform(.94, 1.02), wet=.015)
        for p in [1, 3]:
            kind = 4 if mood in ["human", "night"] else 1
            s.put(drums[kind], at + p + swing * .28, .16 * drum_gain, .04, .18)
        if phrase % 2 == 1 and not breakdown:
            s.put(drums[1], at + 2.75 + swing, .035 * drum_gain, -.12, .20)
        for k in range(8):
            p = k * .5 + (swing if k % 2 else 0)
            s.put(drums[2], at + p, (.061 if k % 2 else .037) * drum_gain * rng.uniform(.75, 1.1), -.25 if k % 2 else .25, .04)
        if not breakdown:
            for p in [1.5, 3.5]:
                s.put(drums[3], at + p + swing, .045 * drum_gain, .25, .08)
        if section > 0 and mood in ["warm", "chrome", "mission"]:
            for k in range(16):
                s.put(drums[5], at + k * .25 + (swing if k % 2 else 0), .04 * drum_gain, math.sin(k) * .4, .07)
        if phrase == 7 and not breakdown:
            for k, p in enumerate([3.0, 3.25, 3.5, 3.75]):
                s.put(drums[4 if mood == "human" else 1], at + p, (.035 + k * .012) * drum_gain, -.25 + k * .15, .2)

        bassline = [(0, root, .65), (1.5, root, .35), (2.25, root + 7, .45), (3.5, root + (12 if phrase % 2 else 7), .35)]
        if mood == "danger":
            bassline = [(k * .5, root + ([0, 0, 12, 0, 0, 7, 0, 12][k]), .32) for k in range(8)]
        elif mood == "human":
            bassline = [(0, root, 1.25), (2.5, root + 7, .7), (3.5, root + 12, .35)]
        for pos, note, length in bassline:
            s.note(note, at + pos, length, "bass", .15 * density, wet=.025)

        # Syncopated Rhodes voicings, occasional upper extensions and humanized strums.
        positions = [(.0, 1.4), (1.75, .7), (3.25, .55)] if mood in ["warm", "human", "chrome"] else [(0, 2.2), (2.75, .75)]
        if breakdown:
            positions = [(0, 3.0)]
        for pos, length in positions:
            for j, note in enumerate(chord):
                s.note(note, at + pos + j * .012 + rng.uniform(-.005, .005), length, "rhodes",
                       .044 * c["keys"] * rng.uniform(.84, 1.05), -.4 + j * .2, .4)

        arp_steps = [0, 2, 4, 1, 3, 2, 4, 1]
        if mood in ["tech", "mission", "danger"]:
            arp_steps = [0, 2, 1, 4, 2, 3, 1, 4]
        for k, degree in enumerate(arp_steps):
            if breakdown and k % 2:
                continue
            note = chord[degree] + (12 if mood in ["tech", "night", "noir"] else 0)
            if mood == "danger":
                note = chord[degree] + (12 if k % 3 == 0 else 0)
            s.note(note, at + k * .5 + swing * (k % 2), .23, "pluck", c["arp"] * .050 * density,
                   -.62 if k % 2 else .62, .42)

        # A theme is stated in phrases with rests, answered and varied in later sections.
        if phrase in [0, 1, 2, 4, 5, 6] and not (section == 0 and phrase < 2):
            motif = motifs[mood]
            index = (phrase * 2 + (2 if section % 3 == 1 else 0)) % len(motif)
            notes = [motif[index], motif[(index + 1) % 8], motif[(index + 3) % 8]]
            placements = [(.5, .70), (1.75, .95), (3.0, .65)]
            if mood in ["noir", "night", "human"]:
                placements = [(.5, 1.25), (2.5, 1.05)]
            for k, (pos, length) in enumerate(placements):
                note = notes[k]
                if section == 3 and phrase >= 4 and mood == "hope":
                    note += 12
                voice = "bell" if mood == "tech" else "rhodes" if mood == "human" else "lead"
                s.note(note, at + pos, length, voice, c["lead"] * .063 * (.72 if breakdown else 1),
                       .12 * math.sin(bar), .48)
        if phrase in [3, 7] and section > 0:
            for k, note in enumerate(chord[-3:][::-1]):
                s.note(note + 12, at + 1.5 + k * .6, .6, "bell", .016, -.3 + k * .3, .65)
    return s.finish()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tracks", nargs="*", choices=list(SCORES))
    args = parser.parse_args()
    if not shutil.which("ffmpeg"):
        raise SystemExit("ffmpeg must be on PATH")
    OUT.mkdir(parents=True, exist_ok=True)
    for name in args.tracks or SCORES:
        c = SCORES[name]
        print(f"Composing {name}: {c['bars']} bars at {c['bpm']} BPM", flush=True)
        mix = render(name)
        with tempfile.TemporaryDirectory(prefix="neon-score-") as temporary:
            pcm = Path(temporary) / "master.wav"
            wavfile.write(pcm, SR, mix)
            subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", str(pcm),
                            "-c:a", "libvorbis", "-q:a", "6", "-ar", str(SR),
                            "-metadata", f"title={c['title']}", "-metadata", "artist=Neon District Original Score",
                            "-metadata", f"comment=Original local composition; seed={c['seed']}; BPM={c['bpm']}",
                            str(OUT / f"{name}.ogg")], check=True)
        print(f"Saved {name}.ogg: {len(mix)/SR:.2f}s stereo; peak {20*np.log10(np.abs(mix).max()):.1f} dBFS", flush=True)


if __name__ == "__main__":
    main()
