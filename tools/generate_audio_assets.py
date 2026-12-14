#!/usr/bin/env python3
"""RE:CORE / Part 8 - procedural audio asset generator.

Creates every music loop and sound effect used by AudioManager as 16-bit mono
PCM WAV files under assets/audio/. Only the Python standard library is used,
so the generator works on any machine with Python 3:

    python tools/generate_audio_assets.py

Music loops are mathematically seamless: every oscillator frequency is
quantised to a whole number of cycles per loop, every rhythmic event is mixed
circularly (an event that runs past the loop end wraps to the loop start) and
every event envelope starts and ends at zero. Sound effects are one-shot
buffers with short edge fades.

The output is deterministic (fixed random seeds), so re-running the script
reproduces the same files byte for byte.
"""

from __future__ import annotations

import math
import random
import struct
import wave
from pathlib import Path

SR = 22050
TAU = math.tau
ROOT = Path(__file__).resolve().parent.parent
MUSIC_DIR = ROOT / "assets" / "audio" / "music"
SFX_DIR = ROOT / "assets" / "audio" / "sfx"

# ---------------------------------------------------------------------------
# Note helpers
# ---------------------------------------------------------------------------
NOTE_INDEX = {
    "C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5,
    "F#": 6, "Gb": 6, "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10,
    "B": 11,
}


def note(name: str) -> float:
    """Frequency in Hz of a note name such as 'D3', 'F#4' or 'Bb2'."""
    if len(name) >= 2 and name[1] in "#b":
        pitch, octave = name[:2], int(name[2:])
    else:
        pitch, octave = name[:1], int(name[1:])
    midi = 12 * (octave + 1) + NOTE_INDEX[pitch]
    return 440.0 * (2.0 ** ((midi - 69) / 12.0))


def clamp(value: float, low: float, high: float) -> float:
    return low if value < low else high if value > high else value


# ---------------------------------------------------------------------------
# Writing
# ---------------------------------------------------------------------------
def write_wav(path: Path, samples: list[float], peak: float = 0.85,
              edge_fade: bool = False) -> None:
    """Normalises `samples` to `peak` and writes a 16-bit mono WAV file."""
    if edge_fade:
        # Short linear fades so one-shot effects never click.
        fade = min(64, len(samples) // 8)
        for i in range(fade):
            gain = i / fade
            samples[i] *= gain
            samples[-1 - i] *= gain
    maximum = max((abs(v) for v in samples), default=0.0) or 1.0
    scale = peak / maximum
    frames = bytearray()
    for value in samples:
        sample = int(round(clamp(value * scale, -1.0, 1.0) * 32767.0))
        frames += struct.pack("<h", sample)
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(SR)
        handle.writeframes(bytes(frames))
    print("  %-58s %6.2f s  %7d bytes" % (path.relative_to(ROOT).as_posix(),
                                         len(samples) / SR, len(frames)))


# ---------------------------------------------------------------------------
# Loop builder
# ---------------------------------------------------------------------------
class Loop:
    """Circular mono buffer: events that run past the end wrap to the start."""

    def __init__(self, seconds: float):
        self.seconds = seconds
        self.size = int(round(seconds * SR))
        self.buf = [0.0] * self.size
        self.rng = random.Random(0)
        self.rng_seed = 0

    def seed(self, value: int) -> None:
        self.rng_seed = value
        self.rng = random.Random(value)

    def q(self, freq: float) -> float:
        """Quantises a frequency to whole cycles per loop (seamless phase)."""
        return max(1, round(freq * self.seconds)) / self.seconds

    def event(self, start: float, duration: float, fn, gain: float = 1.0) -> None:
        """Mixes fn(t, duration) -> amplitude starting at `start` seconds."""
        total = int(round(duration * SR))
        offset = int(round(start * SR)) % self.size
        buf = self.buf
        size = self.size
        for i in range(total):
            value = fn(i / SR, duration)
            if value:
                index = offset + i
                if index >= size:
                    index -= size
                buf[index] += value * gain

    def add_pad(self, start: float, duration: float, freq: float, gain: float,
                attack: float = 1.0, release: float = 1.6, partials: float = 0.35,
                center: float = 0.0, spread: float = 0.0) -> None:
        """Slow-attack pad voice rendered as one wrapped event.

        `partials` sets the brightness (weight of the 2nd and 3rd harmonics).
        `center` / `spread` delay / lengthen the event so overlapping chords
        cross-fade instead of stopping abruptly.
        """
        freq_q = self.q(freq)
        total = duration + spread
        phase0 = 0.0  # every event is phase-aligned to zero at start and end
        del phase0

        def voice(t: float, dur: float) -> float:
            env = 1.0
            if t < attack:
                env = 0.5 - 0.5 * math.cos(math.pi * t / attack)
            tail = dur - t
            if tail < release:
                env *= 0.5 - 0.5 * math.cos(math.pi * max(tail, 0.0) / release)
            x = TAU * freq_q * t
            value = math.sin(x)
            if partials > 0.0:
                value += partials * math.sin(2.0 * x + 0.4)
                value += partials * 0.45 * math.sin(3.0 * x + 0.9)
                value += partials * 0.2 * math.sin(4.0 * x)
            return env * value

        self.event(start - center, total, voice, gain)

    def add_bell(self, start: float, freq: float, gain: float, decay: float = 3.0,
                 duration: float = 2.4, echo: bool = True, bright: float = 0.5) -> None:
        """Sparse bell / pluck note: decaying additive partials (+ echoes)."""
        freq_q = self.q(freq)

        def voice(t: float, dur: float) -> float:
            attack = 0.012
            env = (t / attack) if t < attack else 1.0
            env *= math.exp(-t * decay)
            tail = dur - t
            if tail < 0.05:
                env *= tail / 0.05
            x = TAU * freq_q * t
            value = math.sin(x)
            value += bright * 0.55 * math.sin(2.0 * x) * math.exp(-t * 5.0)
            value += bright * 0.28 * math.sin(3.01 * x) * math.exp(-t * 10.0)
            value += bright * 0.15 * math.sin(4.02 * x) * math.exp(-t * 16.0)
            return env * value

        self.event(start, duration, voice, gain)
        if echo:
            self.event(start + 0.30, duration, voice, gain * 0.34)
            self.event(start + 0.60, duration, voice, gain * 0.14)

    def add_sub(self, start: float, duration: float, freq: float, gain: float,
                attack: float = 0.6, release: float = 1.2) -> None:
        freq_q = self.q(freq)

        def voice(t: float, dur: float) -> float:
            env = 1.0
            if t < attack:
                env = 0.5 - 0.5 * math.cos(math.pi * t / attack)
            tail = dur - t
            if tail < release:
                env *= 0.5 - 0.5 * math.cos(math.pi * max(tail, 0.0) / release)
            x = TAU * freq_q * t
            return env * (math.sin(x) + 0.18 * math.sin(2.0 * x))

        self.event(start, duration, voice, gain)

    def add_kick(self, start: float, gain: float, f_start: float = 128.0,
                 f_end: float = 44.0, decay: float = 9.0, punch: float = 1.0,
                 duration: float = 0.5) -> None:
        def voice(t: float, dur: float) -> float:
            # Exponential pitch drop + amplitude decay; starts and ends at zero.
            freq = f_end + (f_start - f_end) * math.exp(-t * 26.0)
            phase = TAU * (f_end * t + (f_start - f_end) * (1.0 - math.exp(-t * 26.0)) / 26.0)
            env = math.exp(-t * decay)
            attack = min(1.0, t / 0.002)
            return env * attack * (math.sin(phase) + 0.12 * punch * math.sin(2.0 * phase))

        self.event(start, duration, voice, gain)

    def add_noise_hit(self, start: float, gain: float, decay: float,
                      lowpass: float = 0.0, duration: float = 0.25,
                      tone: float = 0.0) -> None:
        """Noise burst (hat / snare / shaker), optionally high-passed."""
        rng = random.Random(self.rng_seed * 7919 + int(round(start * 1000.0)))

        def voice(t: float, dur: float) -> float:
            env = math.exp(-t * decay) * min(1.0, t / 0.0015)
            tail = dur - t
            if tail < 0.01:
                env *= tail / 0.01
            white = rng.uniform(-1.0, 1.0)
            if lowpass > 0.0:
                # One-pole low-pass: smooth the noise into a softer thump.
                self_value = getattr(voice, "state", 0.0)
                self_value += (white - self_value) * lowpass
                setattr(voice, "state", self_value)
                noise = self_value
            else:
                self_value = getattr(voice, "state_prev", 0.0)
                setattr(voice, "state_prev", white)
                noise = white - self_value  # crude high-pass -> ticks / hats
            value = noise
            if tone > 0.0:
                value += tone * math.sin(TAU * 185.0 * t) * math.exp(-t * 20.0)
            return env * value

        self.event(start, duration, voice, gain)

    def add_pulse(self, start: float, freq: float, gain: float, duration: float = 0.3,
                  decay: float = 8.0, brightness: float = 0.55, attack: float = 0.004) -> None:
        """Short rhythmic bass / synth pulse (saw-ish additive, rounded decay)."""
        def voice(t: float, dur: float) -> float:
            env = min(1.0, t / attack) * math.exp(-t * decay)
            tail = dur - t
            if tail < 0.02:
                env *= tail / 0.02
            x = TAU * freq * t
            value = math.sin(x)
            value += brightness * 0.5 * math.sin(2.0 * x)
            value += brightness * 0.32 * math.sin(3.0 * x)
            value += brightness * 0.18 * math.sin(4.0 * x)
            value += brightness * 0.1 * math.sin(5.0 * x)
            return env * value

        self.event(start, duration, voice, gain)

    def add_riser(self, start: float, duration: float, gain: float,
                  f_start: float = 220.0, f_end: float = 880.0) -> None:
        def voice(t: float, dur: float) -> float:
            progress = t / dur
            env = math.sin(math.pi * progress) ** 1.5
            freq = f_start * ((f_end / f_start) ** progress)
            phase = TAU * freq * t
            return env * (math.sin(phase) + 0.3 * math.sin(2.0 * phase))

        self.event(start, duration, voice, gain)


# ---------------------------------------------------------------------------
# Music composition helpers
# ---------------------------------------------------------------------------
def chord_notes(names: list[str], gain: float, bright: float = 0.3,
                detune: float = 0.0) -> list[tuple[float, float]]:
    """Returns (freq, gain) pairs for a chord voicing."""
    result = []
    for index, name in enumerate(names):
        freq = note(name)
        level = gain * (1.0 if index == 0 else 0.62)
        result.append((freq, level))
        if detune > 0.0:
            result.append((freq * (1.0 - detune), level * 0.45))
            result.append((freq * (1.0 + detune), level * 0.45))
    return result


def compose_menu() -> Loop:
    """Main menu: spacious, mysterious, hopeful. 24 s, 6 chords x 4 s."""
    loop = Loop(24.0)
    loop.seed(101)
    chords = [
        (["D3", "A3", "D4", "F4", "A4"], "D2"),
        (["Bb2", "F3", "A3", "D4", "F4"], "Bb1"),
        (["F2", "C3", "E3", "A3", "C4"], "F2"),
        (["C3", "G3", "D4", "E4", "G4"], "C2"),
        (["G2", "D3", "F3", "Bb3", "D4"], "G2"),
        (["A2", "E3", "A3", "D4", "E4"], "A1"),
    ]
    chord_len = 4.0
    for index, (names, bass) in enumerate(chords):
        t0 = index * chord_len
        for freq, level in chord_notes(names, 0.16, detune=0.0022):
            loop.add_pad(t0, chord_len, freq, level, attack=1.3, release=1.9,
                         partials=0.32, center=0.55, spread=1.1)
        loop.add_sub(t0, chord_len, note(bass), 0.34, attack=0.9, release=1.4)
        # Very soft upper shimmer (two octaves above the chord root).
        loop.add_pad(t0, chord_len, note(names[-1]) * 2.0, 0.035,
                     attack=1.8, release=2.0, partials=0.1, center=0.7, spread=1.2)

    melody = [
        (0.50, "D5"), (1.50, "A4"), (2.50, "F5"), (3.25, "E5"),
        (4.50, "D5"), (5.50, "F5"), (6.50, "A5"), (7.25, "F5"),
        (8.50, "E5"), (9.50, "C5"), (10.50, "A4"), (11.25, "C5"),
        (12.50, "G4"), (13.50, "E5"), (14.50, "D5"), (15.25, "G5"),
        (16.50, "Bb4"), (17.50, "D5"), (18.50, "F5"), (19.25, "D5"),
        (20.50, "E5"), (21.50, "D5"), (22.50, "A4"), (23.25, "E5"),
    ]
    for t, name in melody:
        loop.add_bell(t, note(name), 0.20, decay=2.6, duration=2.2, bright=0.45)
    return loop


def compose_base() -> Loop:
    """Base hub: calm, warm ambient pad. 24 s, 4 chords x 6 s."""
    loop = Loop(24.0)
    loop.seed(202)
    chords = [
        (["G2", "D3", "A3", "B3", "D4"], "G2", 1.5),
        (["E2", "B2", "G3", "D4", "B3"], "E2", 0.0),
        (["C2", "G2", "E3", "B3", "D4"], "C2", 0.0),
        (["D2", "A2", "E3", "A3", "D4"], "D2", 0.0),
    ]
    chord_len = 6.0
    for index, (names, bass, _unused) in enumerate(chords):
        t0 = index * chord_len
        for freq, level in chord_notes(names, 0.15, detune=0.0018):
            loop.add_pad(t0, chord_len, freq, level, attack=2.0, release=2.8,
                         partials=0.24, center=0.8, spread=1.6)
        loop.add_sub(t0, chord_len, note(bass), 0.30, attack=1.2, release=2.0)
    # Slow kalimba-like arpeggio in G major pentatonic, one note every 1.5 s.
    arpeggio = [
        "D4", "G4", "B4", "D5", "B4", "G4",
        "B3", "E4", "G4", "B4", "G4", "E4",
        "C4", "E4", "G4", "B4", "D5", "B4",
        "A3", "D4", "E4", "A4", "D5", "A4",
    ]
    for index, name in enumerate(arpeggio):
        level = 0.16 if index % 3 == 0 else 0.10
        loop.add_bell(index * 1.5 + 0.25, note(name), level, decay=2.2,
                      duration=2.6, echo=True, bright=0.35)
    return loop


def compose_dungeon() -> Loop:
    """Dungeon: tense, rhythmic, 90 BPM, D Phrygian. 16 s = 6 bars."""
    loop = Loop(16.0)
    loop.seed(303)
    beat = 16.0 / 24.0
    bars = [
        (["D2"], ["D4", "A3", "F4", "A3", "Eb4", "A3", "D4", "C4"]),
        (["D2"], ["D4", "A3", "F4", "A3", "Eb4", "A3", "D4", "A3"]),
        (["F2"], ["F4", "C4", "A4", "C4", "G4", "C4", "F4", "Eb4"]),
        (["D2"], ["D4", "A3", "F4", "A3", "Eb4", "A3", "D4", "C4"]),
        (["Eb2"], ["Eb4", "Bb3", "G4", "Bb3", "F4", "Bb3", "Eb4", "D4"]),
        (["A1", "D2"], ["A3", "E4", "A4", "E4", "D4", "E4", "A3", "C4"]),
    ]
    # Low drone with a slow beating fifth (both frequencies quantised).
    d2 = note("D2")
    loop.add_pad(0.0, 16.0, d2, 0.20, attack=0.8, release=0.8, partials=0.5)
    loop.add_pad(0.0, 16.0, d2 * 1.006, 0.16, attack=0.8, release=0.8, partials=0.4)
    loop.add_pad(0.0, 16.0, note("A2"), 0.07, attack=1.2, release=1.0, partials=0.3)
    loop.add_sub(0.0, 16.0, note("D1"), 0.14, attack=1.0, release=1.0)

    accent = [1.0, 0.5, 0.72, 0.5, 1.0, 0.5, 0.72, 0.6]
    for bar_index, (bass_notes, ostinato) in enumerate(bars):
        bar_start = bar_index * 4 * beat
        for step in range(8):
            t = bar_start + step * beat * 0.5
            # Bass pulse on every eighth note.
            bass = bass_notes[0] if step < 6 or len(bass_notes) == 1 else bass_notes[1]
            loop.add_pulse(t, note(bass), 0.34 * accent[step], duration=beat * 0.52,
                           decay=7.5, brightness=0.7)
            # Ostinato pluck on every eighth note (slightly late for groove).
            loop.add_bell(t + beat * 0.02, note(ostinato[step]), 0.17,
                          decay=9.0, duration=0.9, echo=False, bright=0.6)
            # Hats: soft on the beat, brighter on the off-beat.
            offbeat = (step % 2) == 1
            loop.add_noise_hit(t, 0.14 if offbeat else 0.07, decay=42.0,
                               duration=0.12)
            if offbeat:
                loop.add_noise_hit(t + beat * 0.25, 0.05, decay=70.0, duration=0.08)
        # Taiko-like low hits: strong at bar start, medium on beat 3.
        loop.add_kick(bar_start, 0.62, f_start=110.0, f_end=42.0, decay=9.0)
        loop.add_kick(bar_start + beat * 2.0, 0.40, f_start=100.0, f_end=42.0, decay=10.0)
        loop.add_noise_hit(bar_start + beat * 3.5, 0.13, decay=22.0, lowpass=0.25,
                           duration=0.22, tone=0.25)
    # Uneasy rising tension every 8 beats (three times per loop).
    for start in (0.0, 8.0, 12.0):
        loop.add_riser(start, 2.5, 0.045, 160.0, 420.0)
    return loop


def compose_boss() -> Loop:
    """Boss: epic, urgent, 120 BPM, D minor. 16 s = 8 bars."""
    loop = Loop(16.0)
    loop.seed(404)
    beat = 0.5
    bars = [
        ("D2", ["D4", "F4", "A4", "D5"], ["D3", "A3", "D4", "F4"]),
        ("D2", ["D4", "F4", "A4", "D5"], ["D3", "A3", "D4", "F4"]),
        ("Bb1", ["Bb3", "D4", "F4", "Bb4"], ["Bb2", "F3", "Bb3", "D4"]),
        ("C2", ["C4", "E4", "G4", "C5"], ["C3", "G3", "C4", "E4"]),
        ("D2", ["D4", "F4", "A4", "D5"], ["D3", "A3", "D4", "F4"]),
        ("F2", ["F4", "A4", "C5", "F5"], ["F3", "C4", "F4", "A4"]),
        ("G2", ["G4", "Bb4", "D5", "G5"], ["G3", "D4", "G4", "Bb4"]),
        ("A1", ["A3", "C#4", "E4", "A4"], ["A2", "E3", "A3", "C#4"]),
    ]
    bass_accent = [1.0, 0.55, 0.78, 0.55, 0.95, 0.55, 0.78, 0.62]
    arp_order = [0, 1, 2, 3, 2, 1, 2, 3, 0, 1, 2, 3, 2, 3, 1, 2]
    for bar_index, (bass_name, arp_notes, pad_notes) in enumerate(bars):
        bar_start = bar_index * 4 * beat
        bass = note(bass_name)
        # Brass-like chord pad (slightly detuned).
        for freq, level in chord_notes(pad_notes, 0.11, detune=0.0025):
            loop.add_pad(bar_start, 4 * beat, freq, level, attack=0.06, release=0.3,
                         partials=0.85, center=0.0, spread=0.0)
        # Driving bass: eighth notes with an octave jump on the last two.
        for step in range(8):
            t = bar_start + step * beat * 0.5
            level = bass * (2.0 if step in (6, 7) and bar_index % 2 == 1 else 1.0)
            loop.add_pulse(t, level, 0.40 * bass_accent[step], duration=beat * 0.5,
                           decay=8.5, brightness=0.85)
        # Fast 16th-note arpeggio.
        for step in range(16):
            t = bar_start + step * beat * 0.25
            idx = arp_order[step]
            loop.add_bell(t, note(arp_notes[idx]), 0.15 if step % 4 == 0 else 0.10,
                          decay=13.0, duration=0.55, echo=False, bright=0.7)
        # Timpani-like accents + snare backbeat + 16th hats.
        loop.add_kick(bar_start, 0.66, f_start=135.0, f_end=48.0, decay=10.0, duration=0.45)
        loop.add_kick(bar_start + beat * 2.0, 0.52, f_start=125.0, f_end=48.0, decay=11.0, duration=0.45)
        for back in (1, 3):
            loop.add_noise_hit(bar_start + beat * back, 0.28, decay=24.0, duration=0.22,
                               tone=0.45)
        for step in range(16):
            t = bar_start + step * beat * 0.25
            level = 0.11 if step % 4 == 2 else 0.055
            loop.add_noise_hit(t, level, decay=60.0, duration=0.1)
        # End-of-bar tom fill on odd bars.
        if bar_index % 2 == 1:
            for k, offset in enumerate((3.25, 3.5, 3.75)):
                loop.add_kick(bar_start + beat * offset, 0.28 + 0.06 * k,
                              f_start=150.0 + 20.0 * k, f_end=70.0, decay=16.0,
                              duration=0.25)
    # High tension line (D5 / Eb5 beating) softly through the whole loop.
    loop.add_pad(0.0, 16.0, note("D5"), 0.028, attack=1.0, release=1.0, partials=0.2)
    loop.add_pad(0.0, 16.0, note("Eb5"), 0.022, attack=1.0, release=1.0, partials=0.2)
    return loop


# ---------------------------------------------------------------------------
# Sound effects (one-shot buffers)
# ---------------------------------------------------------------------------
def sfx_buffer(duration: float, fn) -> list[float]:
    size = int(round(duration * SR))
    return [fn(i / SR, duration) for i in range(size)]


def compose_attack_swing() -> list[float]:
    rng = random.Random(501)
    duration = 0.24
    size = int(duration * SR)
    buf = [0.0] * size
    prev = 0.0
    for i in range(size):
        t = i / SR
        progress = t / duration
        env = math.sin(math.pi * progress) ** 2 * (1.0 - 0.35 * progress)
        white = rng.uniform(-1.0, 1.0)
        highpassed = white - prev
        prev = white
        freq = 1250.0 * (1.0 - progress) + 260.0
        tone = math.sin(TAU * freq * t)
        buf[i] = env * (0.85 * highpassed + 0.4 * tone)
    return buf


def compose_enemy_hit() -> list[float]:
    rng = random.Random(502)
    duration = 0.20
    size = int(duration * SR)
    buf = [0.0] * size
    low = 0.0
    for i in range(size):
        t = i / SR
        white = rng.uniform(-1.0, 1.0)
        low += (white - low) * 0.22
        thump_freq = 58.0 + 150.0 * math.exp(-t * 28.0)
        thump = math.sin(TAU * thump_freq * t) * math.exp(-t * 20.0)
        noise = (low + 0.35 * white) * math.exp(-t * 46.0)
        click = white * math.exp(-t * 320.0) * 0.5
        buf[i] = thump + 0.85 * noise + click
    return buf


def compose_dodge() -> list[float]:
    rng = random.Random(503)
    duration = 0.22
    size = int(duration * SR)
    buf = [0.0] * size
    prev = 0.0
    phase = 0.0
    for i in range(size):
        t = i / SR
        progress = t / duration
        env = math.sin(math.pi * progress) ** 1.3
        white = rng.uniform(-1.0, 1.0)
        highpassed = white - prev
        prev = white
        freq = 300.0 * ((1500.0 / 300.0) ** progress)
        phase += TAU * freq / SR
        air = math.sin(phase)
        buf[i] = env * (0.7 * highpassed * (0.5 + progress) + 0.35 * air)
    return buf


def compose_player_hurt() -> list[float]:
    rng = random.Random(504)
    duration = 0.34
    size = int(duration * SR)
    buf = [0.0] * size
    phase = 0.0
    low = 0.0
    for i in range(size):
        t = i / SR
        progress = t / duration
        env = math.exp(-t * 6.5) * min(1.0, t / 0.004)
        freq = 340.0 * (0.42 ** progress) * (1.0 + 0.03 * math.sin(TAU * 28.0 * t))
        phase += TAU * freq / SR
        value = math.sin(phase)
        value += 0.45 * math.sin(2.0 * phase)
        value += 0.28 * math.sin(3.0 * phase)
        value += 0.15 * math.sin(4.0 * phase)
        white = rng.uniform(-1.0, 1.0)
        low += (white - low) * 0.3
        crackle = low * math.exp(-t * 30.0) * 0.8 + (white - low) * 0.15
        buf[i] = env * value + crackle
    return buf


def compose_chest_open() -> list[float]:
    rng = random.Random(505)
    duration = 0.72
    size = int(duration * SR)
    buf = [0.0] * size
    # Creak of the lid: low rising saw-ish tone with mechanical noise.
    low = 0.0
    phase = 0.0
    for i in range(size):
        t = i / SR
        if t > 0.26:
            continue
        progress = t / 0.26
        env = math.sin(math.pi * progress) ** 0.8
        freq = 95.0 + 55.0 * progress + 6.0 * math.sin(TAU * 34.0 * t)
        phase += TAU * freq / SR
        value = math.sin(phase) + 0.4 * math.sin(2.0 * phase) + 0.2 * math.sin(3.0 * phase)
        white = rng.uniform(-1.0, 1.0)
        low += (white - low) * 0.35
        buf[i] += env * (0.55 * value + 0.4 * low)
    # Three bright gem-like chimes (E5, B5, E6).
    for start, freq_name, gain in ((0.14, "E5", 0.55), (0.25, "B5", 0.5), (0.36, "E6", 0.55)):
        f = note(freq_name)
        start_i = int(start * SR)
        for i in range(start_i, size):
            t = (i - start_i) / SR
            env = min(1.0, t / 0.004) * math.exp(-t * 5.5)
            x = TAU * f * t
            value = math.sin(x) + 0.45 * math.sin(2.0 * x) * math.exp(-t * 7.0) \
                + 0.2 * math.sin(3.0 * x) * math.exp(-t * 12.0)
            buf[i] += gain * env * value
    return buf


def compose_loot_pickup() -> list[float]:
    duration = 0.26
    size = int(duration * SR)
    buf = [0.0] * size
    for start, freq_name, gain, decay in ((0.0, "A5", 0.8, 26.0), (0.075, "E6", 0.9, 16.0)):
        f = note(freq_name)
        start_i = int(start * SR)
        for i in range(start_i, size):
            t = (i - start_i) / SR
            env = min(1.0, t / 0.003) * math.exp(-t * decay)
            x = TAU * f * t
            buf[i] += gain * env * (math.sin(x) + 0.3 * math.sin(2.0 * x) * math.exp(-t * 18.0))
    return buf


def compose_ability_activate() -> list[float]:
    rng = random.Random(508)
    duration = 0.48
    size = int(duration * SR)
    buf = [0.0] * size
    phase = 0.0
    prev = 0.0
    for i in range(size):
        t = i / SR
        progress = t / duration
        env = (math.sin(math.pi * progress) ** 0.7) * (1.0 - 0.25 * progress)
        freq = 220.0 * ((990.0 / 220.0) ** progress)
        phase += TAU * freq / SR
        value = math.sin(phase) + 0.35 * math.sin(2.0 * phase) + 0.2 * math.sin(3.0 * phase)
        white = rng.uniform(-1.0, 1.0)
        highpassed = white - prev
        prev = white
        sweep = env * (0.75 * value + 0.3 * highpassed * progress)
        # Shimmer ping that arrives when the sweep peaks.
        ping = 0.0
        if t > 0.16:
            pt = t - 0.16
            ping_env = min(1.0, pt / 0.004) * math.exp(-pt * 12.0)
            ping = 0.45 * ping_env * (math.sin(TAU * 1760.0 * pt) + 0.4 * math.sin(TAU * 2637.0 * pt))
        buf[i] = sweep + ping
    return buf


def compose_ui_click() -> list[float]:
    duration = 0.075
    size = int(duration * SR)
    buf = [0.0] * size
    for i in range(size):
        t = i / SR
        env = math.exp(-t * 70.0)
        buf[i] = env * (math.sin(TAU * 1180.0 * t) + 0.5 * math.sin(TAU * 2360.0 * t)) \
            + math.exp(-t * 500.0) * 0.3 * math.sin(TAU * 3200.0 * t)
    return buf


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------
TRACKS = [
    ("menu_theme.wav", compose_menu, 0.82),
    ("base_ambient.wav", compose_base, 0.82),
    ("dungeon_tense.wav", compose_dungeon, 0.84),
    ("boss_epic.wav", compose_boss, 0.86),
]
EFFECTS = [
    ("attack_swing.wav", compose_attack_swing, 0.80),
    ("enemy_hit.wav", compose_enemy_hit, 0.88),
    ("dodge.wav", compose_dodge, 0.70),
    ("player_hurt.wav", compose_player_hurt, 0.88),
    ("chest_open.wav", compose_chest_open, 0.85),
    ("loot_pickup.wav", compose_loot_pickup, 0.78),
    ("ability_activate.wav", compose_ability_activate, 0.82),
    ("ui_click.wav", compose_ui_click, 0.50),
]


def main() -> None:
    print("RE:CORE audio generator -> %s" % (ROOT / "assets" / "audio").as_posix())
    print("[music] seamless loops")
    for file_name, composer, peak in TRACKS:
        loop = composer()
        seam = abs(loop.buf[0] - loop.buf[-1])
        peak_before = max(abs(v) for v in loop.buf) or 1.0
        write_wav(MUSIC_DIR / file_name, loop.buf, peak)
        print("           seam discontinuity: %.5f of peak" % (seam / peak_before))
    print("[sfx] one-shot effects")
    for file_name, composer, peak in EFFECTS:
        write_wav(SFX_DIR / file_name, composer(), peak, edge_fade=True)
    print("Done.")


if __name__ == "__main__":
    main()
