# Omi Bench for macOS

The Mac worker keeps the iCloud transcription queue moving while the
iPhone owns the pendant. On the same Wi-Fi network, open Omi Bench on both
devices and enter the six digits shown on the Mac. The iPhone submits the code
automatically. Tap the Mac icon to check activity or pair manually. **Forget Mac**
removes the saved pairing. The Mac gives paired phone
requests priority between iCloud jobs. The iPhone bundle identifier used to locate the
Drive container is `OMI_IOS_BUNDLE_IDENTIFIER` in `Info.plist` (or the matching
UserDefaults key).

Build with `bash Mac/build.sh run` from the app folder. Open the status window
from the Dock, Command–Tab or the waveform menu. Select **Install model**
once to download Parakeet and Community-1. Choose a folder if
your iPhone uses a custom export location. The target uses the pinned FluidAudio package and the
shared `Storage`, `Audio`, and `Models/Engines.swift` sources from the parent
project. No recording data is created by the build.

The Mac status window shows its current queue and session count. Activity log
retains the latest 200 events. The iPhone shows the Mac’s reported total and
separate counts for direct Wi-Fi returns and verified iCloud imports. On the
phone, results appear after their recording metadata and audio match the local copy.
