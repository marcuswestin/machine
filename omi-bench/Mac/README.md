# Omi Bench for macOS

The Mac worker keeps the iCloud transcription queue moving while the
iPhone owns the pendant. It stores a pairing secret in the Mac user's
preferences and displays it for the direct Wi-Fi handoff. It gives paired phone
requests priority between iCloud jobs. The iPhone bundle identifier used to locate the
Drive container is `OMI_IOS_BUNDLE_IDENTIFIER` in `Info.plist` (or the matching
UserDefaults key).

Build with `bash Mac/build.sh run` from the app folder. Open the status window
from the Dock, Command–Tab or the waveform menu. Select **Install model**
once to download Parakeet and Community-1. Choose a folder if
your iPhone uses a custom export location. The target uses the pinned FluidAudio package and the
shared `Storage`, `Audio`, and `Models/Engines.swift` sources from the parent
project. No recording data is created by the build.
