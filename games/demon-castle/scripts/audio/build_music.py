#!/usr/bin/env python3
"""Render the original MIDI soundtrack and procedural SFX for the Godot port.

This tool deliberately keeps large third-party tools out of the repository.
FluidSynth and GeneralUser GS are resolved from PATH, explicit environment
variables, or the per-user temp cache. On Windows x64 the missing tools can be
downloaded automatically.

Examples:
    python scripts/audio/build_music.py
    python scripts/audio/build_music.py --force
    python scripts/audio/build_music.py --verify-only
    python scripts/audio/build_music.py --sfx-only --force
"""

from __future__ import annotations

import argparse
import array
import hashlib
import json
import math
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request
import wave
import zipfile
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterable


ROOT = Path(__file__).resolve().parents[2]
SOURCE_MANIFEST = Path(__file__).with_name("midi_manifest.json")
AUDIO_ROOT = ROOT / "godot" / "assets" / "audio"
GENERATED_MANIFEST = AUDIO_ROOT / "audio_manifest.json"
DEFAULT_CACHE = Path(tempfile.gettempdir()) / "demoncastle-audio"

FLUIDSYNTH_VERSION = "2.6.3"
FLUIDSYNTH_URL = (
    "https://github.com/FluidSynth/fluidsynth/releases/download/"
    f"v{FLUIDSYNTH_VERSION}/fluidsynth-v{FLUIDSYNTH_VERSION}-win10-x64-cpp11.zip"
)
FLUIDSYNTH_SHA256 = "5522023a247de0e7d27c7678733d5abe7a591ef3b5fa400a520b8b50e0ae3791"

SOUNDFONT_VERSION = "2.0.3"
SOUNDFONT_URL = "https://www.schristiancollins.com/generaluser/GeneralUser-GS.sf2"
SOUNDFONT_SHA256 = "9575028c7a1f589f5770fccc8cff2734566af40cd26ed836944e9a5152688cfe"


class BuildError(RuntimeError):
    pass


def log(message: str) -> None:
    print(message, flush=True)


def sha256_file(path: Path, chunk_size: int = 1024 * 1024) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        while True:
            chunk = handle.read(chunk_size)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest()


def download_file(url: str, destination: Path, expected_sha256: str = "") -> None:
    destination.parent.mkdir(parents=True, exist_ok=True)
    partial = destination.with_suffix(destination.suffix + ".part")
    if partial.exists():
        partial.unlink()
    log(f"Downloading {url}")
    request = urllib.request.Request(url, headers={"User-Agent": "DemonCastle-audio-build/1.0"})
    started = time.monotonic()
    with urllib.request.urlopen(request, timeout=60) as response, partial.open("wb") as handle:
        total = int(response.headers.get("Content-Length", "0") or 0)
        received = 0
        last_report = 0.0
        while True:
            chunk = response.read(1024 * 256)
            if not chunk:
                break
            handle.write(chunk)
            received += len(chunk)
            now = time.monotonic()
            if now - last_report >= 2.0:
                if total > 0:
                    log(f"  {received / 1048576:.1f}/{total / 1048576:.1f} MiB")
                else:
                    log(f"  {received / 1048576:.1f} MiB")
                last_report = now
    elapsed = max(0.001, time.monotonic() - started)
    if expected_sha256:
        actual = sha256_file(partial)
        if actual.casefold() != expected_sha256.casefold():
            partial.unlink(missing_ok=True)
            raise BuildError(
                f"Checksum mismatch for {url}: expected {expected_sha256}, got {actual}"
            )
    partial.replace(destination)
    log(f"  cached {destination} ({destination.stat().st_size / 1048576:.1f} MiB, "
        f"{destination.stat().st_size / 1048576 / elapsed:.1f} MiB/s)")


def find_fluidsynth(cache_dir: Path, allow_download: bool) -> Path:
    explicit = os.environ.get("FLUIDSYNTH_BIN", "").strip()
    if explicit:
        candidate = Path(explicit).expanduser()
        if candidate.is_file():
            return candidate
        raise BuildError(f"FLUIDSYNTH_BIN does not point to a file: {candidate}")

    from_path = shutil.which("fluidsynth")
    if from_path:
        return Path(from_path)

    cached = sorted((cache_dir / "fluidsynth").glob("*/bin/fluidsynth.exe"))
    if cached:
        return cached[0]

    if os.name != "nt":
        raise BuildError(
            "FluidSynth was not found. Install it with your package manager "
            "(for example, `brew install fluid-synth` or `apt install fluidsynth`) "
            "or set FLUIDSYNTH_BIN."
        )
    if not allow_download:
        raise BuildError("FluidSynth was not found and downloads are disabled.")

    archive = cache_dir / "fluidsynth.zip"
    if not archive.is_file() or sha256_file(archive).casefold() != FLUIDSYNTH_SHA256:
        download_file(FLUIDSYNTH_URL, archive, FLUIDSYNTH_SHA256)
    extract_dir = cache_dir / "fluidsynth"
    if not extract_dir.exists():
        log(f"Extracting {archive.name}")
        with zipfile.ZipFile(archive) as bundle:
            bundle.extractall(extract_dir)
    cached = sorted(extract_dir.glob("*/bin/fluidsynth.exe"))
    if not cached:
        raise BuildError(f"FluidSynth executable was not found inside {extract_dir}")
    return cached[0]


def find_soundfont(cache_dir: Path, allow_download: bool) -> Path:
    explicit = os.environ.get("DEMONCASTLE_SF2", "").strip()
    if explicit:
        candidate = Path(explicit).expanduser()
        if candidate.is_file():
            return candidate
        raise BuildError(f"DEMONCASTLE_SF2 does not point to a file: {candidate}")

    candidates = [
        cache_dir / "GeneralUser-GS.sf2",
        cache_dir / "GeneralUser-GS" / "GeneralUser-GS.sf2",
    ]
    for candidate in candidates:
        if candidate.is_file():
            return candidate

    if not allow_download:
        raise BuildError("GeneralUser GS was not found and downloads are disabled.")
    destination = cache_dir / "GeneralUser-GS.sf2"
    download_file(SOUNDFONT_URL, destination, SOUNDFONT_SHA256)
    return destination


def run_checked(command: list[str], description: str, timeout: int = 600) -> subprocess.CompletedProcess[str]:
    process = subprocess.run(
        command,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        timeout=timeout,
        encoding="utf-8",
        errors="replace",
    )
    if process.returncode != 0:
        stdout = process.stdout.strip()
        stderr = process.stderr.strip()
        details = "\n".join(value for value in (stdout, stderr) if value)
        raise BuildError(f"{description} failed with exit code {process.returncode}\n{details}")
    return process


def render_midi(
    fluidsynth: Path,
    soundfont: Path,
    midi_path: Path,
    output_wav: Path,
    render: dict[str, Any],
) -> None:
    output_wav.parent.mkdir(parents=True, exist_ok=True)
    command = [
        str(fluidsynth),
        "-ni",
        "-q",
        "-r",
        str(int(render["sample_rate"])),
        "-g",
        f"{float(render['fluidsynth_gain']):.3f}",
        "-L",
        "2",
        "-O",
        "s16",
        "-F",
        str(output_wav),
        "-o",
        "synth.reverb.active=1",
        "-o",
        "synth.reverb.damp=0.30",
        "-o",
        "synth.reverb.level=0.70",
        "-o",
        "synth.reverb.room-size=0.50",
        "-o",
        "synth.reverb.width=0.80",
        "-o",
        "synth.chorus.active=1",
        "-o",
        "synth.chorus.depth=3.60",
        "-o",
        "synth.chorus.level=0.55",
        "-o",
        "synth.chorus.nr=4",
        "-o",
        "synth.chorus.speed=0.36",
        str(soundfont),
        str(midi_path),
    ]
    run_checked(command, f"FluidSynth render for {midi_path.name}", timeout=600)
    if not output_wav.is_file() or output_wav.stat().st_size <= 44:
        raise BuildError(f"FluidSynth did not produce audio for {midi_path}")


def last_audible_frame(wav_path: Path, threshold_db: float) -> tuple[int, int, int]:
    threshold = max(1, round(32767.0 * math.pow(10.0, threshold_db / 20.0)))
    with wave.open(str(wav_path), "rb") as reader:
        channels = reader.getnchannels()
        sample_width = reader.getsampwidth()
        frame_rate = reader.getframerate()
        total_frames = reader.getnframes()
        if sample_width != 2:
            raise BuildError(f"Expected 16-bit PCM from FluidSynth, got {sample_width * 8}-bit")
        if channels not in (1, 2):
            raise BuildError(f"Expected mono or stereo render, got {channels} channels")

        chunk_frames = 262144
        position = total_frames
        while position > 0:
            start = max(0, position - chunk_frames)
            reader.setpos(start)
            raw = reader.readframes(position - start)
            samples = array.array("h")
            samples.frombytes(raw)
            if sys.byteorder != "little":
                samples.byteswap()
            if len(samples) == 0:
                break
            low = min(samples)
            high = max(samples)
            if max(abs(low), abs(high)) > threshold:
                for frame in range((position - start) - 1, -1, -1):
                    base = frame * channels
                    peak = max(abs(samples[base + channel]) for channel in range(channels))
                    if peak > threshold:
                        return start + frame, frame_rate, channels
                return start, frame_rate, channels
            position = start
    raise BuildError(f"No audible frames found in {wav_path}")


def measure_loudness(ffmpeg: Path, audio_path: Path) -> tuple[float, float]:
    command = [
        str(ffmpeg),
        "-hide_banner",
        "-nostats",
        "-i",
        str(audio_path),
        "-filter_complex",
        "ebur128=peak=true",
        "-f",
        "null",
        "-",
    ]
    process = subprocess.run(
        command,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        encoding="utf-8",
        errors="replace",
    )
    if process.returncode != 0:
        raise BuildError(f"Could not measure loudness for {audio_path}")
    output = process.stderr
    integrated_matches = re.findall(r"I:\s*(-?\d+(?:\.\d+)?)\s+LUFS", output)
    peak_matches = re.findall(r"Peak:\s*(-?\d+(?:\.\d+)?)\s+dBFS", output)
    if not integrated_matches or not peak_matches:
        raise BuildError(f"Loudness summary was missing for {audio_path}")
    return float(integrated_matches[-1]), float(peak_matches[-1])


def trim_wav(source: Path, destination: Path, last_frame: int, pad_seconds: float) -> float:
    with wave.open(str(source), "rb") as reader:
        parameters = reader.getparams()
        frame_rate = reader.getframerate()
        total_frames = reader.getnframes()
        keep_frames = min(total_frames, last_frame + 1 + round(frame_rate * pad_seconds))
        if keep_frames <= 0:
            raise BuildError(f"Trim produced an empty file for {source}")
        reader.setpos(0)
        frames = reader.readframes(keep_frames)
    with wave.open(str(destination), "wb") as writer:
        writer.setparams(parameters)
        writer.writeframes(frames)
    return keep_frames / frame_rate


def encode_music(
    ffmpeg: Path,
    source: Path,
    destination: Path,
    duration: float,
    input_lufs: float,
    input_peak: float,
    loop: bool,
    title: str,
    render: dict[str, Any],
) -> tuple[float, float]:
    target_lufs = float(render["target_lufs"])
    max_peak = float(render["max_true_peak_dbfs"])
    gain_for_loudness = target_lufs - input_lufs
    gain_for_peak = max_peak - input_peak
    gain_db = min(gain_for_loudness, gain_for_peak)

    fade_in = float(render["loop_fade_in_seconds"] if loop else 0.01)
    fade_out = float(render["loop_fade_out_seconds"] if loop else render["one_shot_fade_out_seconds"])
    fade_out = min(fade_out, max(0.01, duration * 0.25))
    fade_start = max(0.0, duration - fade_out)
    filters = [
        f"volume={gain_db:.4f}dB",
        f"afade=t=in:st=0:d={fade_in:.4f}",
        f"afade=t=out:st={fade_start:.4f}:d={fade_out:.4f}",
    ]
    destination.parent.mkdir(parents=True, exist_ok=True)
    command = [
        str(ffmpeg),
        "-y",
        "-hide_banner",
        "-loglevel",
        "error",
        "-i",
        str(source),
        "-af",
        ",".join(filters),
        "-ar",
        str(int(render["sample_rate"])),
        "-ac",
        str(int(render["channels"])),
        "-c:a",
        "libvorbis",
        "-q:a",
        str(int(render["ogg_quality"])),
        "-metadata",
        f"title={title}",
        "-metadata",
        "artist=DemonCastle fan conversion",
        "-metadata",
        "comment=Derived from the original MIDI soundtrack; non-commercial fan project",
        str(destination),
    ]
    run_checked(command, f"OGG encode for {destination.name}", timeout=300)
    return gain_db, float(render["target_lufs"])


def verify_audio(ffprobe: Path, path: Path) -> dict[str, Any]:
    if not path.is_file() or path.stat().st_size == 0:
        raise BuildError(f"Audio output is missing or empty: {path}")
    command = [
        str(ffprobe),
        "-v",
        "error",
        "-show_entries",
        "stream=codec_name,sample_rate,channels,bit_rate:format=duration,size",
        "-of",
        "json",
        str(path),
    ]
    process = run_checked(command, f"ffprobe verification for {path.name}", timeout=60)
    payload = json.loads(process.stdout)
    streams = payload.get("streams", [])
    if len(streams) != 1:
        raise BuildError(f"Expected one audio stream in {path}, got {len(streams)}")
    stream = streams[0]
    if str(stream.get("codec_name", "")).lower() != "vorbis":
        raise BuildError(f"{path.name} is not Vorbis: {stream.get('codec_name')}")
    if int(stream.get("sample_rate", 0)) != 44100:
        raise BuildError(f"{path.name} is not 44.1 kHz: {stream.get('sample_rate')}")
    if int(stream.get("channels", 0)) != 2:
        raise BuildError(f"{path.name} is not stereo: {stream.get('channels')}")
    duration = float(payload.get("format", {}).get("duration", 0.0))
    if duration < 0.04:
        raise BuildError(f"{path.name} has an implausible duration: {duration}")
    return {
        "codec": "vorbis",
        "sample_rate": 44100,
        "channels": 2,
        "duration_seconds": round(duration, 3),
        "size_bytes": path.stat().st_size,
        "sha256": sha256_file(path),
    }


def synthesis_envelope(position: float, duration: float, attack: float, decay: float) -> float:
    if position < 0.0 or position >= duration:
        return 0.0
    attack_gain = 1.0 if attack <= 0.0 else min(1.0, position / attack)
    return attack_gain * math.exp(-position / max(0.001, decay))


def add_tone(
    buffer: list[float],
    start_seconds: float,
    duration: float,
    frequency: float,
    gain: float,
    attack: float = 0.004,
    decay: float = 0.2,
    end_frequency: float | None = None,
    harmonics: Iterable[tuple[float, float]] = ((2.0, 0.16), (3.0, 0.05)),
) -> None:
    start = max(0, round(start_seconds * SYNTH_RATE))
    count = min(round(duration * SYNTH_RATE), len(buffer) - start)
    if count <= 0:
        return
    phase = 0.0
    for index in range(count):
        time_seconds = index / SYNTH_RATE
        mix = 0.0 if end_frequency is None else (time_seconds / max(0.001, duration))
        current_frequency = frequency
        if end_frequency is not None:
            current_frequency = frequency + (end_frequency - frequency) * mix
        phase += 2.0 * math.pi * current_frequency / SYNTH_RATE
        sample = math.sin(phase)
        for multiple, level in harmonics:
            sample += level * math.sin(phase * multiple)
        envelope = synthesis_envelope(time_seconds, duration, attack, decay)
        buffer[start + index] += gain * envelope * sample


def add_noise(
    buffer: list[float],
    start_seconds: float,
    duration: float,
    gain: float,
    decay: float,
    smoothing: float,
    rng: random.Random,
) -> None:
    start = max(0, round(start_seconds * SYNTH_RATE))
    count = min(round(duration * SYNTH_RATE), len(buffer) - start)
    if count <= 0:
        return
    filtered = 0.0
    for index in range(count):
        time_seconds = index / SYNTH_RATE
        filtered += smoothing * (rng.uniform(-1.0, 1.0) - filtered)
        envelope = synthesis_envelope(time_seconds, duration, 0.002, decay)
        buffer[start + index] += gain * envelope * filtered


def synthesize_sfx(kind: str) -> list[float]:
    rng = random.Random(f"demoncastle-sfx:{kind}")
    if kind == "confirm":
        length = 0.30
        buffer = [0.0] * round(length * SYNTH_RATE)
        add_tone(buffer, 0.00, 0.22, 784.0, 0.48, decay=0.075)
        add_tone(buffer, 0.055, 0.24, 1174.66, 0.36, decay=0.090)
    elif kind == "cancel":
        length = 0.26
        buffer = [0.0] * round(length * SYNTH_RATE)
        add_tone(buffer, 0.00, 0.20, 523.25, 0.42, decay=0.075, end_frequency=392.0)
        add_tone(buffer, 0.055, 0.20, 392.0, 0.30, decay=0.095)
    elif kind == "cursor":
        length = 0.08
        buffer = [0.0] * round(length * SYNTH_RATE)
        add_tone(buffer, 0.0, 0.065, 1450.0, 0.32, attack=0.001, decay=0.020)
    elif kind == "hit":
        length = 0.20
        buffer = [0.0] * round(length * SYNTH_RATE)
        add_noise(buffer, 0.0, 0.12, 0.80, 0.030, 0.25, rng)
        add_tone(buffer, 0.0, 0.17, 150.0, 0.75, attack=0.001, decay=0.045, end_frequency=62.0)
    elif kind == "critical":
        length = 0.34
        buffer = [0.0] * round(length * SYNTH_RATE)
        add_noise(buffer, 0.0, 0.20, 0.90, 0.045, 0.20, rng)
        add_tone(buffer, 0.0, 0.28, 190.0, 0.82, attack=0.001, decay=0.080, end_frequency=48.0)
        add_tone(buffer, 0.018, 0.24, 1320.0, 0.25, decay=0.050, harmonics=((2.0, 0.25),))
    elif kind == "guard":
        length = 0.28
        buffer = [0.0] * round(length * SYNTH_RATE)
        add_tone(buffer, 0.0, 0.25, 880.0, 0.38, decay=0.075, harmonics=((1.51, 0.24), (2.73, 0.15)))
        add_noise(buffer, 0.0, 0.10, 0.45, 0.020, 0.35, rng)
    elif kind == "heal":
        length = 0.82
        buffer = [0.0] * round(length * SYNTH_RATE)
        for index, frequency in enumerate((523.25, 659.25, 783.99, 1046.50)):
            add_tone(
                buffer,
                0.02 + index * 0.095,
                0.58 - index * 0.055,
                frequency,
                0.28,
                decay=0.22,
            )
        add_noise(buffer, 0.05, 0.55, 0.10, 0.23, 0.08, rng)
    elif kind == "pickup":
        length = 0.48
        buffer = [0.0] * round(length * SYNTH_RATE)
        add_tone(buffer, 0.00, 0.30, 1318.51, 0.34, decay=0.12)
        add_tone(buffer, 0.09, 0.36, 1975.53, 0.28, decay=0.15)
        add_tone(buffer, 0.18, 0.26, 2637.02, 0.16, decay=0.11)
    elif kind == "door":
        length = 0.58
        buffer = [0.0] * round(length * SYNTH_RATE)
        add_noise(buffer, 0.0, 0.40, 0.55, 0.17, 0.05, rng)
        add_tone(buffer, 0.16, 0.34, 58.0, 0.70, attack=0.002, decay=0.11, end_frequency=42.0)
        add_noise(buffer, 0.30, 0.16, 0.32, 0.045, 0.18, rng)
    elif kind == "encounter":
        length = 0.90
        buffer = [0.0] * round(length * SYNTH_RATE)
        add_tone(buffer, 0.0, 0.72, 55.0, 0.40, attack=0.08, decay=0.50, end_frequency=110.0)
        add_noise(buffer, 0.0, 0.62, 0.38, 0.30, 0.10, rng)
        add_tone(buffer, 0.42, 0.38, 220.0, 0.60, decay=0.16, end_frequency=440.0)
        add_tone(buffer, 0.52, 0.32, 440.0, 0.38, decay=0.14, end_frequency=880.0)
    elif kind == "save":
        length = 0.58
        buffer = [0.0] * round(length * SYNTH_RATE)
        for start, frequency in ((0.0, 523.25), (0.025, 659.25), (0.050, 783.99)):
            add_tone(buffer, start, 0.48, frequency, 0.25, decay=0.19)
        add_tone(buffer, 0.14, 0.34, 1046.50, 0.20, decay=0.13)
    elif kind == "defeat":
        length = 1.28
        buffer = [0.0] * round(length * SYNTH_RATE)
        for start, frequency in ((0.0, 440.0), (0.16, 349.23), (0.32, 293.66)):
            add_tone(buffer, start, 0.78, frequency, 0.30, attack=0.01, decay=0.38)
        add_tone(buffer, 0.0, 1.05, 55.0, 0.35, attack=0.05, decay=0.60)
        add_noise(buffer, 0.24, 0.55, 0.10, 0.25, 0.05, rng)
    elif kind == "flee":
        length = 0.38
        buffer = [0.0] * round(length * SYNTH_RATE)
        add_noise(buffer, 0.0, 0.32, 0.50, 0.12, 0.03, rng)
        add_tone(buffer, 0.0, 0.28, 880.0, 0.18, decay=0.09, end_frequency=220.0)
    else:
        raise BuildError(f"Unknown SFX recipe: {kind}")
    return buffer


def normalize(buffer: list[float], peak: float = 0.62) -> list[float]:
    maximum = max((abs(sample) for sample in buffer), default=0.0)
    if maximum <= 0.00001:
        raise BuildError("Synthesized SFX is silent")
    gain = peak / maximum
    return [max(-1.0, min(1.0, sample * gain)) for sample in buffer]


def write_stereo_wav(mono: list[float], destination: Path, width_ms: float = 4.0) -> None:
    delay = max(0, round(SYNTH_RATE * width_ms / 1000.0))
    stereo = array.array("h")
    for index, sample in enumerate(mono):
        left = sample
        delayed_index = index - delay
        right = mono[delayed_index] if delayed_index >= 0 else 0.0
        stereo.append(max(-32767, min(32767, round(left * 32767.0))))
        stereo.append(max(-32767, min(32767, round(right * 32767.0))))
    destination.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(destination), "wb") as writer:
        writer.setnchannels(2)
        writer.setsampwidth(2)
        writer.setframerate(SYNTH_RATE)
        writer.writeframes(stereo.tobytes())


def encode_sfx(ffmpeg: Path, source_wav: Path, destination: Path) -> None:
    destination.parent.mkdir(parents=True, exist_ok=True)
    command = [
        str(ffmpeg),
        "-y",
        "-hide_banner",
        "-loglevel",
        "error",
        "-i",
        str(source_wav),
        "-ar",
        str(SYNTH_RATE),
        "-ac",
        "2",
        "-c:a",
        "libvorbis",
        "-q:a",
        "4",
        "-metadata",
        "artist=DemonCastle procedural SFX",
        "-metadata",
        "comment=Generated in-house from simple oscillators and noise; no sampled assets",
        str(destination),
    ]
    run_checked(command, f"OGG encode for {destination.name}", timeout=120)


def load_manifest() -> dict[str, Any]:
    if not SOURCE_MANIFEST.is_file():
        raise BuildError(f"Source manifest is missing: {SOURCE_MANIFEST}")
    return json.loads(SOURCE_MANIFEST.read_text(encoding="utf-8"))


def resolve_path(value: str) -> Path:
    path = Path(value)
    return path if path.is_absolute() else ROOT / path


def build_music(
    manifest: dict[str, Any],
    fluidsynth: Path,
    soundfont: Path,
    ffmpeg: Path,
    ffprobe: Path,
    force: bool,
) -> list[dict[str, Any]]:
    render = manifest["render"]
    records: list[dict[str, Any]] = []
    with tempfile.TemporaryDirectory(prefix="demoncastle-music-") as temp_name:
        temp_dir = Path(temp_name)
        for index, track in enumerate(manifest["tracks"], start=1):
            track_id = str(track["id"])
            midi_path = resolve_path(str(track["midi"]))
            output_path = resolve_path(str(track["output"]))
            if not midi_path.is_file():
                raise BuildError(f"Missing MIDI source for {track_id}: {midi_path}")
            log(f"[{index:02d}/{len(manifest['tracks']):02d}] {track_id}")
            if output_path.is_file() and not force:
                log("  existing OGG kept; use --force to rebuild")
            else:
                rendered_wav = temp_dir / f"{track_id}-full.wav"
                trimmed_wav = temp_dir / f"{track_id}-trim.wav"
                render_midi(fluidsynth, soundfont, midi_path, rendered_wav, render)
                last_frame, frame_rate, channels = last_audible_frame(
                    rendered_wav, float(render["tail_gate_dbfs"])
                )
                with wave.open(str(rendered_wav), "rb") as rendered_reader:
                    full_frames = rendered_reader.getnframes()
                duration = trim_wav(
                    rendered_wav,
                    trimmed_wav,
                    last_frame,
                    float(render["tail_pad_seconds"]),
                )
                input_lufs, input_peak = measure_loudness(ffmpeg, trimmed_wav)
                gain_db, output_target = encode_music(
                    ffmpeg,
                    trimmed_wav,
                    output_path,
                    duration,
                    input_lufs,
                    input_peak,
                    bool(track.get("loop", True)),
                    str(track.get("title", track_id)),
                    render,
                )
                log(
                    f"  {full_frames / frame_rate:.2f}s render -> {duration:.2f}s trim; "
                    f"{input_lufs:.1f} LUFS, peak {input_peak:.1f} dBFS; "
                    f"gain {gain_db:+.1f} dB"
                )
            stream = verify_audio(ffprobe, output_path)
            output_lufs, output_peak = measure_loudness(ffmpeg, output_path)
            if output_peak > -0.8:
                raise BuildError(f"{track_id} exceeds the safe peak: {output_peak:.2f} dBFS")
            records.append(
                {
                    "id": track_id,
                    "midi": str(track["midi"]),
                    "output": str(track["output"]),
                    "title": str(track.get("title", track_id)),
                    "usage": str(track.get("usage", "")),
                    "loop": bool(track.get("loop", True)),
                    "integrated_lufs": round(output_lufs, 1),
                    "true_peak_dbfs": round(output_peak, 1),
                    **stream,
                }
            )
            log(
                f"  OK {stream['duration_seconds']:.2f}s, {stream['size_bytes'] / 1024:.0f} KiB, "
                f"{output_lufs:.1f} LUFS / {output_peak:.1f} dBFS peak"
            )
    return records


def build_sfx(
    manifest: dict[str, Any],
    ffmpeg: Path,
    ffprobe: Path,
    force: bool,
) -> list[dict[str, Any]]:
    records: list[dict[str, Any]] = []
    with tempfile.TemporaryDirectory(prefix="demoncastle-sfx-") as temp_name:
        temp_dir = Path(temp_name)
        for index, entry in enumerate(manifest["sfx"], start=1):
            sfx_id = str(entry["id"])
            output_path = resolve_path(str(entry["output"]))
            log(f"[{index:02d}/{len(manifest['sfx']):02d}] sfx/{sfx_id}")
            if output_path.is_file() and not force:
                log("  existing OGG kept; use --force to rebuild")
            else:
                mono = normalize(synthesize_sfx(str(entry["kind"])))
                wav_path = temp_dir / f"{sfx_id}.wav"
                write_stereo_wav(mono, wav_path)
                encode_sfx(ffmpeg, wav_path, output_path)
            stream = verify_audio(ffprobe, output_path)
            records.append(
                {
                    "id": sfx_id,
                    "output": str(entry["output"]),
                    "description": str(entry.get("description", "")),
                    **stream,
                }
            )
            log(f"  OK {stream['duration_seconds']:.2f}s, {stream['size_bytes'] / 1024:.1f} KiB")
    return records


def write_generated_manifest(
    source_manifest: dict[str, Any],
    music_records: list[dict[str, Any]],
    sfx_records: list[dict[str, Any]],
) -> None:
    total_bytes = sum(record["size_bytes"] for record in music_records + sfx_records)
    payload = {
        "schema_version": 1,
        "generated_at_utc": datetime.now(timezone.utc).replace(microsecond=0).isoformat(),
        "generator": "scripts/audio/build_music.py",
        "soundfont": f"GeneralUser GS {SOUNDFONT_VERSION}",
        "fluidsynth": FLUIDSYNTH_VERSION,
        "copyright": source_manifest["source_license"],
        "render": source_manifest["render"],
        "music": music_records,
        "sfx": sfx_records,
        "totals": {
            "music_files": len(music_records),
            "sfx_files": len(sfx_records),
            "total_bytes": total_bytes,
            "total_mib": round(total_bytes / 1048576.0, 2),
        },
    }
    GENERATED_MANIFEST.parent.mkdir(parents=True, exist_ok=True)
    GENERATED_MANIFEST.write_text(
        json.dumps(payload, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )


def verify_only(
    manifest: dict[str, Any],
    ffmpeg: Path,
    ffprobe: Path,
) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    music_records: list[dict[str, Any]] = []
    for track in manifest["tracks"]:
        output_path = resolve_path(str(track["output"]))
        stream = verify_audio(ffprobe, output_path)
        lufs, peak = measure_loudness(ffmpeg, output_path)
        music_records.append(
            {
                "id": str(track["id"]),
                "midi": str(track["midi"]),
                "output": str(track["output"]),
                "title": str(track.get("title", track["id"])),
                "usage": str(track.get("usage", "")),
                "loop": bool(track.get("loop", True)),
                "integrated_lufs": round(lufs, 1),
                "true_peak_dbfs": round(peak, 1),
                **stream,
            }
        )
        log(
            f"VERIFY music/{track['id']}: {stream['duration_seconds']:.2f}s, "
            f"{lufs:.1f} LUFS, {peak:.1f} dBFS peak"
        )
    sfx_records: list[dict[str, Any]] = []
    for entry in manifest["sfx"]:
        output_path = resolve_path(str(entry["output"]))
        stream = verify_audio(ffprobe, output_path)
        sfx_records.append(
            {
                "id": str(entry["id"]),
                "output": str(entry["output"]),
                "description": str(entry.get("description", "")),
                **stream,
            }
        )
        log(f"VERIFY sfx/{entry['id']}: {stream['duration_seconds']:.2f}s")
    return music_records, sfx_records


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--force", action="store_true", help="Rebuild files that already exist")
    parser.add_argument("--verify-only", action="store_true", help="Verify existing OGG files only")
    parser.add_argument("--music-only", action="store_true", help="Build or verify music only")
    parser.add_argument("--sfx-only", action="store_true", help="Build or verify SFX only")
    parser.add_argument(
        "--cache-dir",
        type=Path,
        default=DEFAULT_CACHE,
        help=f"Tool cache directory (default: {DEFAULT_CACHE})",
    )
    parser.add_argument(
        "--no-download",
        action="store_true",
        help="Require FluidSynth and GeneralUser GS to already exist",
    )
    parser.add_argument(
        "--fluidsynth",
        type=Path,
        help="Explicit FluidSynth executable path",
    )
    parser.add_argument(
        "--soundfont",
        type=Path,
        help="Explicit GeneralUser GS .sf2 path",
    )
    args = parser.parse_args()
    if args.music_only and args.sfx_only:
        parser.error("--music-only and --sfx-only are mutually exclusive")
    return args


SYNTH_RATE = 44100


def main() -> int:
    args = parse_args()
    manifest = load_manifest()
    ffmpeg_text = shutil.which("ffmpeg")
    ffprobe_text = shutil.which("ffprobe")
    if not ffmpeg_text or not ffprobe_text:
        raise BuildError("ffmpeg and ffprobe must both be available on PATH")
    ffmpeg = Path(ffmpeg_text)
    ffprobe = Path(ffprobe_text)

    if args.verify_only:
        music_records, sfx_records = verify_only(manifest, ffmpeg, ffprobe)
        write_generated_manifest(manifest, music_records, sfx_records)
        total = sum(record["size_bytes"] for record in music_records + sfx_records)
        log(f"VERIFY_OK files={len(music_records) + len(sfx_records)} total={total / 1048576:.2f} MiB")
        return 0

    cache_dir = args.cache_dir.expanduser().resolve()
    cache_dir.mkdir(parents=True, exist_ok=True)
    music_records: list[dict[str, Any]] = []
    sfx_records: list[dict[str, Any]] = []

    fluidsynth: Path | None = None
    soundfont: Path | None = None
    if not args.sfx_only:
        if args.fluidsynth:
            fluidsynth = args.fluidsynth.expanduser().resolve()
            if not fluidsynth.is_file():
                raise BuildError(f"FluidSynth path does not exist: {fluidsynth}")
        else:
            fluidsynth = find_fluidsynth(cache_dir, not args.no_download)
        if args.soundfont:
            soundfont = args.soundfont.expanduser().resolve()
            if not soundfont.is_file():
                raise BuildError(f"SoundFont path does not exist: {soundfont}")
        else:
            soundfont = find_soundfont(cache_dir, not args.no_download)
        log(f"FluidSynth: {fluidsynth}")
        log(f"SoundFont:  {soundfont}")
        music_records = build_music(
            manifest,
            fluidsynth,
            soundfont,
            ffmpeg,
            ffprobe,
            args.force,
        )

    if not args.music_only:
        sfx_records = build_sfx(manifest, ffmpeg, ffprobe, args.force)

    if args.sfx_only:
        old_manifest: dict[str, Any] = {}
        if GENERATED_MANIFEST.is_file():
            try:
                old_manifest = json.loads(GENERATED_MANIFEST.read_text(encoding="utf-8"))
            except (json.JSONDecodeError, OSError):
                old_manifest = {}
        music_records = old_manifest.get("music", [])
    elif args.music_only:
        old_manifest = {}
        if GENERATED_MANIFEST.is_file():
            try:
                old_manifest = json.loads(GENERATED_MANIFEST.read_text(encoding="utf-8"))
            except (json.JSONDecodeError, OSError):
                old_manifest = {}
        sfx_records = old_manifest.get("sfx", [])

    write_generated_manifest(manifest, music_records, sfx_records)
    total_bytes = sum(record["size_bytes"] for record in music_records + sfx_records)
    log(
        f"BUILD_OK music={len(music_records)} sfx={len(sfx_records)} "
        f"total={total_bytes / 1048576:.2f} MiB"
    )
    log(f"Manifest: {GENERATED_MANIFEST}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except BuildError as error:
        print(f"ERROR: {error}", file=sys.stderr)
        raise SystemExit(1)
