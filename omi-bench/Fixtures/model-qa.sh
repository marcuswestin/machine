#!/bin/bash
set -euo pipefail
out="${1:?Pass a temporary directory}/model-qa"
mkdir "$out"

# Render locally without playback. Keep the reference phrases in the fixture
# manifest only. The device report contains counts, labels and timings.
python3 - "$out" <<'PY'
from array import array
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import wave

out = Path(sys.argv[1])
rate = 16000
voices = {"A": "Samantha", "B": "Daniel", "S": "Alva"}
clips = []

def render(voice, text):
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        path = Path(tmp) / "speech.wav"
        subprocess.run(["say", "-v", voices[voice], "-r", "145", "-o", str(path),
                        "--file-format=WAVE", "--data-format=LEI16@16000", text], check=True)
        with wave.open(str(path)) as wav:
            if (wav.getnchannels(), wav.getsampwidth(), wav.getframerate()) != (1, 2, rate):
                raise ValueError("Expected mono 16 kHz PCM")
            samples = array("h", wav.readframes(wav.getnframes()))
    # Drop only edge padding so the reference intervals follow the actual
    # utterances. Keep a little room for quiet consonants.
    audible = [i for i, value in enumerate(samples) if abs(value) > 150]
    if not audible:
        raise ValueError("Silent synthesized speech")
    return samples[max(0, audible[0] - 320):audible[-1] + 321]

def clip(name, locale, *phrases):
    audio = array("h", [0]) * (rate // 2)
    turns = []
    for gap, voice, text in phrases:
        samples = render(voice, text)
        start = len(audio) + round(gap * rate)
        end = start + len(samples)
        if end > len(audio):
            audio.extend([0] * (end - len(audio)))
        for index, sample in enumerate(samples, start):
            audio[index] += sample // 2
        turns.append(dict(voice=voice, text=text, start=start / rate, end=end / rate))
    audio.extend([0] * (rate // 2))
    path = out / (name + ".wav")
    with wave.open(str(path), "wb") as wav:
        wav.setparams((1, 2, rate, 0, "NONE", ""))
        wav.writeframes(audio.tobytes())
    clips.append(dict(name=name, locale=locale, turns=turns, duration=len(audio) / rate,
                      sha256=hashlib.sha256(path.read_bytes()).hexdigest()))

english = "en-US"
clip("opening", english,
     (0, "A", "I need to charge the camera and pack a spare battery before leaving the house."),
     (3, "A", "Can we meet at the old railway station tomorrow morning before the train arrives?"))
clip("answer", english,
     (0, "B", "That works for me. I will bring the tickets and wait beside the main entrance."))
clip("reply", english,
     (0, "A", "Perfect. I will bring the map and a bottle of water for the walk."))
clip("later", english,
     (0, "A", "The garden needs fresh soil. I should buy some seeds and plant the tomatoes this weekend."))
clip("short", english,
     (0, "A", "Should I bring the red umbrella in case it rains this afternoon?"),
     (0.5, "B", "Yes."),
     (0.5, "A", "I will put it in the front pocket of my backpack."))
clip("overlap", english,
     (0, "A", "I will take the narrow path through the forest and follow the river to the bridge."),
     (-4, "B", "Please remember to bring a warm jacket for the evening walk back to town."))
clip("swedish", "sv-SE",
     (0, "S", "Vi möts vid den gröna cykeln på stationen. Jag tar med en karta och en flaska vatten."))

inventory = subprocess.check_output(["say", "-v", "?"], text=True)
latvian = re.search(r"^(.+?)\s+lv_LV\s", inventory, re.MULTILINE)
if latvian:
    voices["L"] = latvian.group(1)
    clip("latvian", "lv-LV",
         (0, "L", "Mēs tiksimies pie zaļā velosipēda stacijā. Es paņemšu līdzi karti un pudeli ūdens."))
else:
    print("Skipping Latvian. No local lv_LV voice.")

(out / "manifest.json").write_text(json.dumps(dict(voices=voices, clips=clips), ensure_ascii=False))
PY
