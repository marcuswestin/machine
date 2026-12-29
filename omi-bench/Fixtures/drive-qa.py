"""Read only Omi Bench exports, printing counts without paths, device IDs or speech."""

import argparse
import base64
from collections import Counter
import hashlib
import json
import math
from pathlib import Path
import plistlib
import struct
import sys
from uuid import UUID
import wave


def check_export(folder, stats):
    if any(folder.glob(".*.icloud")) or any(folder.glob("*/.*.icloud")):
        raise ValueError("undownloaded recording")
    meta = json.loads((folder / "metadata.json").read_bytes())
    if not folder.name.endswith(meta["id"]) or meta["source"].startswith(
        "Synthetic · "
    ):
        raise ValueError("recording identifier")
    with wave.open(str(folder / "audio.wav")) as audio:
        if (audio.getnchannels(), audio.getframerate(), audio.getsampwidth()) != (
            1,
            16000,
            2,
        ):
            raise ValueError("audio format")
        size = audio.getnframes()
        if (
            size <= 0
            or not math.isfinite(meta["duration"])
            or abs(size / 16000 - meta["duration"]) > 0.001
        ):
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
            key = identity[0].encode() + struct.pack(
                ">QQQ",
                identity[1],
                receipt["dropped"],
                start if start is not None else 2**64 - 1,
            )
            if len(data) != receipt["bytes"] or hashlib.sha256(
                key + data
            ).digest() != base64.b64decode(receipt["sha256"]):
                raise ValueError("packet integrity")
            if start is not None:
                records = receipt["end"] - start
                if (
                    not 1 <= records <= 36
                    or len(data) != records * 444
                    or len(receipt["timestamps"]) != records
                ):
                    raise ValueError("range")
                stats["ring_records"] += records
            previous = (identity, receipt.get("end"))
            stats["chunks"] += 1
    runs = set()
    for run in folder.glob("*/transcript.json"):
        transcript = json.loads(run.read_bytes())
        if (
            transcript["recordingID"] != meta["id"]
            or transcript["id"] != run.parent.name
            or transcript["duration"] != meta["duration"]
            or not run.with_suffix(".md").stat().st_size
        ):
            raise ValueError("transcript link")
        if transcript.get("failure") is None:
            runs.add(transcript["id"])
            stats["transcripts"] += 1
        else:
            stats["failed_runs"] += 1
    for sidecar in folder.glob("*.insights.json"):
        if (
            not (folder / sidecar.name.split(".")[0] / "transcript.json").is_file()
            or not json.loads(sidecar.read_bytes())["summary"]
        ):
            raise ValueError("summary link")
        stats["summaries"] += 1
    stats["clips"] += 1
    return meta["id"], (meta["duration"], runs)


def valid_text(value):
    return isinstance(value, str) and bool(value.strip())


def check_group(folder, clips, stats):
    if any(folder.glob(".*.icloud")):
        raise ValueError("undownloaded group")
    revision = json.loads((folder / "revision.json").read_bytes())
    if (
        revision["revision"] != folder.name
        or str(UUID(folder.name)).upper() != folder.name
    ):
        raise ValueError("revision identifier")
    if (
        not isinstance(revision["id"], str)
        or str(UUID(revision["id"])).upper() != revision["id"]
    ):
        raise ValueError("group identifier")
    draft = revision["draft"]
    ranges = draft["ranges"]
    if (
        draft["kind"] not in ("conversation", "monologue")
        or not isinstance(ranges, list)
        or not ranges
        or not isinstance(draft["segments"], list)
        or not valid_text(draft["evidence"])
    ):
        raise ValueError("group metadata")
    duration = 0
    for part in ranges:
        length, runs = clips[part["recordingID"]]
        if not 0 <= part["start"] < part["end"] <= length:
            raise ValueError("recording range")
        if part.get("runID") is not None and part["runID"] not in runs:
            raise ValueError("run reference")
        duration += part["end"] - part["start"]
    if not math.isfinite(duration):
        raise ValueError("group duration")
    for line in draft["segments"]:
        source = line["source"]
        if not valid_text(line["text"]) or not any(
            part["recordingID"] == source["recordingID"]
            and part.get("runID") == source.get("runID")
            and part["start"] <= source["start"] < source["end"] <= part["end"]
            for part in ranges
        ):
            raise ValueError("group transcript link")
    sidecar = folder / "insights.json"
    if sidecar.exists():
        insights = json.loads(sidecar.read_bytes())
        if (
            not valid_text(insights["summary"])
            or not isinstance(insights["topics"], list)
            or not all(map(valid_text, insights["topics"]))
            or not isinstance(insights["events"], list)
        ):
            raise ValueError("group summary")
        for event in insights["events"]:
            if (
                not valid_text(event["title"])
                or not 0 <= event["start"] < event["end"] <= duration
            ):
                raise ValueError("group moment")
        stats["group_summaries"] += 1
        stats["group_moments"] += len(insights["events"])
    stats["group_revisions"] += 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--folder", type=Path, help="Override the signed app's default Drive folder"
    )
    parser.add_argument(
        "--require-ring",
        action="store_true",
        help="Fail if only live or imported clips exist",
    )
    args = parser.parse_args()
    root = args.folder
    if root is None:
        info = (
            Path(__file__).resolve().parents[1]
            / ".build/Xcode/Build/Products/Debug-iphoneos/OmiBench.app/Info.plist"
        )
        try:
            bundle = plistlib.loads(info.read_bytes())["CFBundleIdentifier"]
        except (OSError, ValueError, KeyError):
            print("Signed build unavailable. Specify --folder.", file=sys.stderr)
            return 1
        root = (
            Path.home()
            / "Library/Mobile Documents"
            / ("iCloud~" + bundle.replace(".", "~"))
            / "Documents"
        )
    stats = Counter()
    clips = {}
    for folder in root.glob("????-??-??/* · *"):
        try:
            identifier, clip = check_export(folder, stats)
            if identifier in clips:
                raise ValueError("duplicate recording")
            clips[identifier] = clip
        except (
            OSError,
            ValueError,
            TypeError,
            KeyError,
            wave.Error,
            EOFError,
            struct.error,
            OverflowError,
        ) as error:
            stats["incomplete_or_invalid"] += 1
            print("Incomplete or invalid export", type(error).__name__, file=sys.stderr)
    for folder in (root / "Groups").glob("*"):
        if folder.name.startswith(".") and not folder.name.endswith(".icloud"):
            continue
        try:
            check_group(folder, clips, stats)
        except (OSError, ValueError, TypeError, KeyError, OverflowError) as error:
            stats["incomplete_or_invalid"] += 1
            print("Incomplete or invalid group", type(error).__name__, file=sys.stderr)
    print(json.dumps(stats, sort_keys=True))
    return int(
        not stats["clips"]
        or stats["incomplete_or_invalid"]
        or (args.require_ring and not stats["ring_records"])
    )


if __name__ == "__main__":
    sys.exit(main())
