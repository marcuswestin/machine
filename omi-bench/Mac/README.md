# Omi Bench for macOS

The Mac worker keeps the iCloud transcription queue moving while the
iPhone owns the pendant. On the same Wi-Fi network, open Omi Bench on both
devices and enter the six digits shown on the Mac. The iPhone submits the code
automatically. Tap the Mac icon to check activity or pair manually. **Forget Mac**
removes the saved pairing. The Mac gives paired phone
requests priority between iCloud jobs. The iPhone bundle identifier used to locate the
Drive container is `OMI_IOS_BUNDLE_IDENTIFIER` in `Info.plist` (or the matching
UserDefaults key).

Run `just setup-omi-bench` from the machine repo to install the Mac companion
in Applications. Quit Omi Bench before replacing an existing build.
For development, use `bash Mac/build.sh run` from the app folder. Open the status window
from the Dock, Command–Tab or the waveform menu. Select **Install model**
once to download Parakeet and Community-1. Choose a folder if
your iPhone uses a custom export location. The target uses the pinned FluidAudio package and the
shared `Storage`, `Audio`, and `Models/Engines.swift` sources from the parent
project. No recording data is created by the build.

Overview shows queue depth, completed jobs and coverage of the readable
iCloud library. Coverage counts recordings with a result, including no-speech
results. The chart separates iCloud work from direct iPhone jobs, starting
with the first completed job after the upgrade. Pendant status comes from
the paired phone and expires after 45 seconds without contact.

Use Command–K to search Conversations or Recordings. The Mac reads the
phone’s active group list when available and uses the newest published
revision per group until it arrives. Voices shows labels scoped to a group.
Notes, typed comments and analysis reruns are local to the Mac. Rerunning
analysis requires macOS 26 or later and Apple Intelligence. Settings contains
pairing and folder controls. Activity log retains the latest 200 events and
omits empty scans. The iPhone shows the Mac’s reported total and
separate counts for direct Wi-Fi returns and verified iCloud imports. On the
phone, results appear after their recording metadata and audio match the local copy.
