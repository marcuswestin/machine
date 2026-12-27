"""Read only Omi Bench exports, printing counts without paths, device IDs or speech."""
import argparse
import base64
from collections import Counter
import hashlib
import json
from pathlib import Path
import plistlib
import struct
import sys
import wave


def check_export(folder, stats):
    meta = json.loads((folder / "metadata.json").read_bytes())
    if not folder.name.endswith(meta["id"]):
        raise ValueError("recording identifier")
    with wave.open(str(folder / "audio.wav")) as audio:
        if (audio.getnchannels(), audio.getframerate(), audio.getsampwidth()) != (1, 16000, 2):
            raise ValueError("audio format")
        size = audio.getnframes()
        if size <= 0 or abs(size / 16000 - meta["duration"]) > .001:
            raise ValueError("duration")
        while size:
            count = min(size, 16000)
            if len(audio.readframes(count)) != count * 2:
                raise ValueError("short WAV")
            size -= count
    if meta["source"] == "Omi pendant":
        chunks = sorted((folder / "raw").glob("[0-9]*"))
        if not chunks:
            raise ValueError("missing packets")
        previous = None
        for number, chunk in enumerate(chunks):
            receipt = json.loads((chunk / "index.json").read_bytes())
            data = (chunk / "packets.bin").read_bytes()
            start = receipt.get("start")
            identity = (receipt["device"], receipt["ring"])
            if int(chunk.name) != number or (number and previous != (identity, start)):
                raise ValueError("sequence gap")
            key = identity[0].encode() + struct.pack(">QQQ", identity[1], receipt["dropped"],
                                                   start if start is not None else 2**64 - 1)
            if len(data) != receipt["bytes"] or hashlib.sha256(key + data).digest() != base64.b64decode(receipt["sha256"]):
                raise ValueError("packet integrity")
            if start is not None:
                records = receipt["end"] - start
                if not 1 <= records <= 36 or len(data) != records * 444 or len(receipt["timestamps"]) != records:
                    raise ValueError("range")
                stats["ring_records"] += records
            previous = (identity, receipt.get("end"))
            stats["chunks"] += 1
    for run in folder.glob("*/transcript.json"):
        transcript = json.loads(run.read_bytes())
        if (transcript["recordingID"] != meta["id"] or transcript["id"] != run.parent.name
                or not run.with_suffix(".md").stat().st_size):
            raise ValueError("transcript link")
        stats["failed_runs" if transcript.get("failure") else "transcripts"] += 1
    for sidecar in folder.glob("*.insights.json"):
        if not (folder / sidecar.name.split(".")[0] / "transcript.json").is_file() or not json.loads(sidecar.read_bytes())["summary"]:
            raise ValueError("summary link")
        stats["summaries"] += 1
    stats["clips"] += 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--folder", type=Path, help="Override the signed app's default Drive folder")
    parser.add_argument("--require-ring", action="store_true", help="Fail if only live or imported clips exist")
    args = parser.parse_args()
    root = args.folder
    if root is None:
        info = Path(__file__).resolve().parents[1] / ".build/Xcode/Build/Products/Debug-iphoneos/OmiBench.app/Info.plist"
        bundle = plistlib.loads(info.read_bytes())["CFBundleIdentifier"]
        root = Path.home() / "Library/Mobile Documents" / ("iCloud~" + bundle.replace(".", "~")) / "Documents"
    stats = Counter()
    for folder in root.glob("????-??-??/* · *"):
        try:
            check_export(folder, stats)
        except (OSError, ValueError, TypeError, KeyError, wave.Error, EOFError, struct.error) as error:
            stats["incomplete_or_invalid"] += 1
            print("Incomplete or invalid export", type(error).__name__, file=sys.stderr)
    print(json.dumps(stats, sort_keys=True))
    return int(not stats["clips"] or stats["incomplete_or_invalid"] or (args.require_ring and not stats["ring_records"]))


if __name__ == "__main__":
    sys.exit(main())
