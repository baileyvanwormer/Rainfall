"""Imports the v1 music into the app bundle and writes the track manifest (RF-201, RF-206).

Source files are named by genre and number (Lofi1.mp3, Jazz3.m4a, ...). Each one is:
  - loudness-normalized with ffmpeg's two-pass loudnorm so every track sits at the same level,
  - given a short fade in and out so track changes never cut abruptly (RF-408),
  - resampled to 44.1 kHz stereo to match the audio engine and the rain loop,
  - encoded to AAC with afconvert, which writes gapless priming info AVAudioFile honors.

Usage: python3 -I scripts/import_music.py <source-folder>
Needs ffmpeg (Homebrew) and afconvert (built into macOS).
"""

import hashlib
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
AUDIO = ROOT / "App" / "Resources" / "Audio"
GENRES = {"lofi": "lofi", "jazz": "jazz", "piano": "piano", "ambient": "ambient"}
NAME = re.compile(r"^(lofi|jazz|piano|ambient)(\d+)\.(mp3|m4a|wav|aiff?)$", re.IGNORECASE)

TARGET_LUFS = -18.0
TRUE_PEAK = -1.5
FADE_IN = 1.0
FADE_OUT = 2.0
BITRATE = 192_000


def run(args):
    return subprocess.run(args, check=True, capture_output=True, text=True)


def duration(path):
    out = run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(path)])
    return float(out.stdout.strip())


def measure(path):
    """First loudnorm pass: measure the track's loudness."""
    out = run(["ffmpeg", "-hide_banner", "-nostats", "-i", str(path), "-af",
               f"loudnorm=I={TARGET_LUFS}:TP={TRUE_PEAK}:LRA=11:print_format=json", "-f", "null", "-"])
    start = out.stderr.rindex("{")
    return json.loads(out.stderr[start:out.stderr.index("}", start) + 1])


def convert(source, destination, work):
    m = measure(source)
    length = duration(source)
    wav = work / (destination.stem + ".wav")
    filters = ",".join([
        f"loudnorm=I={TARGET_LUFS}:TP={TRUE_PEAK}:LRA=11:measured_I={m['input_i']}:measured_TP={m['input_tp']}"
        f":measured_LRA={m['input_lra']}:measured_thresh={m['input_thresh']}:offset={m['target_offset']}:linear=true",
        "aresample=44100",
        f"afade=t=in:d={FADE_IN}",
        f"afade=t=out:st={max(0, length - FADE_OUT)}:d={FADE_OUT}",
    ])
    run(["ffmpeg", "-hide_banner", "-y", "-i", str(source), "-af", filters,
         "-ac", "2", "-ar", "44100", "-c:a", "pcm_s16le", str(wav)])
    run(["afconvert", "-f", "m4af", "-d", "aac", "-b", str(BITRATE), str(wav), str(destination)])


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    source_dir = Path(sys.argv[1]).expanduser()
    sources = sorted(
        (p for p in source_dir.iterdir() if NAME.match(p.name)),
        key=lambda p: (list(GENRES).index(NAME.match(p.name)[1].lower()), int(NAME.match(p.name)[2])),
    )
    if not sources:
        sys.exit(f"No files like Lofi1.mp3 in {source_dir}")

    # Replace the previous music; the rain loop and bell stay.
    for old in AUDIO.glob("*.m4a"):
        if old.stem not in ("rain-loop", "bell"):
            old.unlink()

    tracks = []
    with tempfile.TemporaryDirectory() as tmp:
        for source in sources:
            match = NAME.match(source.name)
            genre = GENRES[match[1].lower()]
            track_id = f"{genre}-{int(match[2]):02d}"
            destination = AUDIO / f"{track_id}.m4a"
            convert(source, destination, Path(tmp))
            tracks.append({
                "id": track_id,
                "genre": genre,
                "duration": round(duration(destination), 3),
                "file": f"tracks/{track_id}.m4a",
                "sha256": hashlib.sha256(destination.read_bytes()).hexdigest(),
                "bundled": True,
            })
            print(f"{source.name:<14} -> {destination.name}")

    manifest = {"version": 2, "tracks": tracks}
    (AUDIO / "manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    print(f"manifest.json: {len(tracks)} tracks")


if __name__ == "__main__":
    main()
