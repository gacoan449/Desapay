#!/usr/bin/env python3
"""Generate DesaPay sonic branding assets in assets/sounds/.

Outputs (mono, 44.1 kHz, loudness-normalized, <100 KB each):
  - assets/sounds/desapay_click.mp3       (~0.12s) soft tactile tick
  - assets/sounds/desapay_success.mp3     (~0.75s) ascending crystalline 3-note chime
  - assets/sounds/desapay_alert.mp3       (~0.50s) soft descending double-tone
  - assets/sounds/desapay_notif_brand.mp3 (~1.55s) sonic logo chime (+ optional edge-tts "DesaPay!")
"""

from __future__ import annotations

import math
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

SAMPLE_RATE = 44100
OUT_DIR = Path(__file__).resolve().parent.parent / "assets" / "sounds"


def _normalize(samples: list[float], peak: float = 0.88) -> list[float]:
    max_abs = max((abs(s) for s in samples), default=0.0)
    if max_abs < 1e-9:
        return samples
    gain = peak / max_abs
    return [max(-1.0, min(1.0, s * gain)) for s in samples]


def _apply_fade_out(samples: list[float], fade_ms: float = 20.0) -> list[float]:
    n = len(samples)
    fade_len = min(n, int(SAMPLE_RATE * fade_ms / 1000.0))
    if fade_len <= 0:
        return samples
    out = list(samples)
    for i in range(fade_len):
        t = i / fade_len
        out[n - fade_len + i] *= 0.5 * (1.0 + math.cos(math.pi * t))
    return out


def _apply_reverb(samples: list[float], decays: tuple[tuple[int, float], ...] = ((65, 0.24), (130, 0.14), (210, 0.08))) -> list[float]:
    out = list(samples)
    for delay_ms, gain in decays:
        delay = int(SAMPLE_RATE * delay_ms / 1000.0)
        for i in range(delay, len(out)):
            out[i] += samples[i - delay] * gain
    return out


def _write_wav(path: Path, samples: list[float]) -> None:
    samples = _apply_fade_out(_normalize(samples, peak=0.88), fade_ms=22.0)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        frames = bytearray()
        for s in samples:
            val = int(max(-1.0, min(1.0, s)) * 32767)
            frames += struct.pack("<h", val)
        wf.writeframes(frames)


def _encode_mp3(wav_path: Path, mp3_path: Path, bitrate: str = "96k") -> None:
    subprocess.run(
        [
            "ffmpeg",
            "-y",
            "-hide_banner",
            "-loglevel",
            "error",
            "-i",
            str(wav_path),
            "-ac",
            "1",
            "-ar",
            str(SAMPLE_RATE),
            "-b:a",
            bitrate,
            "-af",
            "loudnorm=I=-16:TP=-1.5:LRA=11",
            str(mp3_path),
        ],
        check=True,
    )


def _add_bell_note(buf: list[float], start_s: float, freq: float, dur_s: float, amp: float = 0.6) -> None:
    start = int(start_s * SAMPLE_RATE)
    length = int(dur_s * SAMPLE_RATE)
    attack = max(1, int(0.008 * SAMPLE_RATE))
    for i in range(length):
        idx = start + i
        if idx >= len(buf):
            break
        t = i / SAMPLE_RATE
        env = (i / attack) if i < attack else math.exp(-4.8 * (t - attack / SAMPLE_RATE) / dur_s)
        # Warm crystalline bell partials
        val = (
            1.00 * math.sin(2.0 * math.pi * freq * t)
            + 0.32 * math.sin(2.0 * math.pi * freq * 2.0 * t) * math.exp(-6.0 * t)
            + 0.14 * math.sin(2.0 * math.pi * freq * 3.0 * t) * math.exp(-9.0 * t)
        )
        buf[idx] += val * env * amp


def gen_click(wav_path: Path) -> None:
    dur = 0.12
    n = int(dur * SAMPLE_RATE)
    samples = [0.0] * n
    for i in range(n):
        t = i / SAMPLE_RATE
        # Soft tactile tick: brief pitched woodblock-like pop + gentle body
        env = math.exp(-52.0 * t) * (1.0 - math.exp(-900.0 * t))
        freq = 1200.0 * math.exp(-18.0 * t) + 320.0
        samples[i] = math.sin(2.0 * math.pi * freq * t) * env * 0.9
    _write_wav(wav_path, samples)


def gen_success(wav_path: Path) -> None:
    dur = 0.78
    buf = [0.0] * int(dur * SAMPLE_RATE)
    # Ascending C5 - E5 - G5 crystalline triad (warm, Apple Pay / GoPay feel)
    _add_bell_note(buf, 0.00, 523.25, 0.42, amp=0.55)
    _add_bell_note(buf, 0.11, 659.25, 0.46, amp=0.60)
    _add_bell_note(buf, 0.22, 783.99, 0.56, amp=0.72)
    _add_bell_note(buf, 0.22, 1046.50, 0.52, amp=0.22)  # soft octave shimmer
    buf = _apply_reverb(buf)
    _write_wav(wav_path, buf)


def gen_alert(wav_path: Path) -> None:
    dur = 0.52
    buf = [0.0] * int(dur * SAMPLE_RATE)
    # Soft descending double-tone (F4 -> D4), gentle and calm
    _add_bell_note(buf, 0.00, 349.23, 0.24, amp=0.55)
    _add_bell_note(buf, 0.16, 293.66, 0.34, amp=0.62)
    buf = _apply_reverb(buf, decays=((55, 0.14),))
    _write_wav(wav_path, buf)


def gen_notif_brand_chime(wav_path: Path) -> None:
    dur = 1.55
    buf = [0.0] * int(dur * SAMPLE_RATE)
    # Signature DesaPay 3-note sonic motif (C5 - E5 - G5) + bright resolving C6 tail
    _add_bell_note(buf, 0.00, 523.25, 0.48, amp=0.45)
    _add_bell_note(buf, 0.13, 659.25, 0.52, amp=0.50)
    _add_bell_note(buf, 0.26, 783.99, 0.70, amp=0.62)
    _add_bell_note(buf, 0.78, 1046.50, 0.72, amp=0.32)
    buf = _apply_reverb(buf, decays=((70, 0.26), (145, 0.15), (240, 0.09)))
    _write_wav(wav_path, buf)


def _try_mix_vocal(chime_wav: Path, mp3_out: Path) -> bool:
    edge_tts = shutil.which("edge-tts")
    if not edge_tts:
        return False
    try:
        voices_out = subprocess.check_output([edge_tts, "--list-voices"], text=True, timeout=20)
        voice = "id-ID-GadisNeural"
        if voice not in voices_out:
            for line in voices_out.splitlines():
                if "id-ID" in line:
                    voice = line.split()[0].strip()
                    break
        with tempfile.TemporaryDirectory() as tmp:
            vocal_mp3 = Path(tmp) / "vocal.mp3"
            subprocess.run(
                [
                    edge_tts,
                    "--voice",
                    voice,
                    "--rate=+6%",
                    "--pitch=+8Hz",
                    "--text",
                    "DesaPay!",
                    "--write-media",
                    str(vocal_mp3),
                ],
                check=True,
                timeout=30,
            )
            subprocess.run(
                [
                    "ffmpeg",
                    "-y",
                    "-hide_banner",
                    "-loglevel",
                    "error",
                    "-i",
                    str(chime_wav),
                    "-i",
                    str(vocal_mp3),
                    "-filter_complex",
                    "[0:a]volume=0.80[c];[1:a]adelay=360|360,volume=1.15[v];[c][v]amix=inputs=2:duration=longest:dropout_transition=0,loudnorm=I=-16:TP=-1.5:LRA=11[out]",
                    "-map",
                    "[out]",
                    "-ac",
                    "1",
                    "-ar",
                    str(SAMPLE_RATE),
                    "-b:a",
                    "96k",
                    "-t",
                    "1.7",
                    str(mp3_out),
                ],
                check=True,
                timeout=30,
            )
        print(f"Mixed DesaPay vocal using edge-tts voice: {voice}")
        return True
    except Exception as exc:
        print(f"edge-tts vocal skipped ({exc}); using chime fallback.")
        return False


def main() -> int:
    if not shutil.which("ffmpeg"):
        print("ERROR: ffmpeg not found in PATH.", file=sys.stderr)
        return 1
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        specs = [
            ("desapay_click", gen_click),
            ("desapay_success", gen_success),
            ("desapay_alert", gen_alert),
        ]
        for name, fn in specs:
            wav_path = tmp_dir / f"{name}.wav"
            mp3_path = OUT_DIR / f"{name}.mp3"
            fn(wav_path)
            _encode_mp3(wav_path, mp3_path, bitrate="96k")

        brand_wav = tmp_dir / "desapay_notif_brand.wav"
        brand_mp3 = OUT_DIR / "desapay_notif_brand.mp3"
        gen_notif_brand_chime(brand_wav)
        if not _try_mix_vocal(brand_wav, brand_mp3):
            _encode_mp3(brand_wav, brand_mp3, bitrate="96k")

    for name in ("desapay_click", "desapay_success", "desapay_alert", "desapay_notif_brand"):
        p = OUT_DIR / f"{name}.mp3"
        size_kb = p.stat().st_size / 1024.0
        print(f"Generated {p.relative_to(OUT_DIR.parent.parent)}: {size_kb:.1f} KB")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
