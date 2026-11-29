# Stag Motion Bands

Early JUCE implementation of a multiband modulation plug-in. The current milestone provides:

- AU, VST3, and Standalone builds on macOS (universal arm64 + x86_64); VST3 and Standalone on Windows and Linux
- An audio-driven FFT spectrum analyzer
- Click-to-create frequency bands
- Draggable crossover dividers
- Double-click crossover removal
- Per-band Solo and Mute controls that affect the audio path
- Custom per-band Chorus, Flanger, and Phaser engines
- Free-running or DAW-tempo-synced modulation with seven musical divisions
- Sine, triangle, saw, and square LFO waveforms
- Selected-band controls for effect type, rate, depth, feedback, wet/dry mix, and stereo spread
- Smoothed modulation parameters to reduce zipper noise during automation
- DAW-automatable and recallable band, modulation, crossover, Solo, and Mute parameters
- Stag brand interface shared with Stag Limiter: violet workspace, cream control deck, Inter type and apricot active states
- Per-band LFO, Envelope, or Transient modulation sources:
  - Envelope follows the band's level in dB; Threshold is the bottom of the swing and
    Threshold + Range the top (defaults -36 dBFS and 18 dB)
  - Transient reacts to hits that jump above the band's recent level, counting only the
    part above Threshold, so hits drive the full swing whatever their level as long as
    Threshold sits below them, while sustained sounds settle back down
  - Attack and Release are time constants of the modulation itself (default 5 ms and
    180 ms), with a live activity meter
- Optional per-band LFO phase retrigger from incoming MIDI note-on messages
- Streamlined four-band maximum with left/right arrow-key navigation
- Double-click band creation and double-click divider removal
- Clickable effect sidebar with contextual, effect-specific minimal controls
- Per-band × buttons that remove and merge bands without hunting for a divider; a band's
  effect and settings travel with it when bands are added or removed, and a new band
  starts with the settings of the band it was split from
- Phase-compensated Linkwitz-Riley crossovers: with every effect off the bands sum flat
- Click-free edits: crossovers glide, Solo/Mute and effect changes ramp, and band-count
  changes fade through silence
- Per-band Tremolo with the same LFO, envelope, stereo, and mix architecture
- Project Sync mode replaces free-rate Hz with musical note divisions
- Auto Pan, Ring Mod, Phase Warp, and single-sideband Frequency Shifter engines; the
  shifter uses an IIR allpass Hilbert pair, so it suppresses the mirror image in low
  bands too

## Build

JUCE 9.0.0 is downloaded by CMake during the first configure.

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Debug
cmake --build build --target StagMotionBands_Standalone -j 4
```

The standalone app is generated under `build/StagMotionBands_artefacts/Debug/Standalone/`.

Build the plug-in formats with:

```sh
cmake --build build --target StagMotionBands_VST3 StagMotionBands_AU -j 4
```

The project intentionally does not copy plug-ins into system folders after building.

## Platforms and CI

| Platform | Architectures | Formats | Minimum OS |
| --- | --- | --- | --- |
| macOS | Universal (arm64 + x86_64) | AU, VST3, Standalone | macOS 11 |
| Windows | x64 | VST3, Standalone | |
| Linux | x64 | VST3, Standalone | |

macOS universal build (Apple silicon and Intel in one binary):

```sh
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release "-DCMAKE_OSX_ARCHITECTURES=arm64;x86_64"
cmake --build build --config Release --parallel --target StagMotionBands_VST3 StagMotionBands_AU StagMotionBands_Standalone
```

Windows x64 (Visual Studio generator, which is multi-config, so pass `--config Release`;
plug-ins link the static MSVC runtime, so no VC++ redistributable is needed):

```sh
cmake -S . -B build -A x64
cmake --build build --config Release --parallel --target StagMotionBands_VST3 StagMotionBands_Standalone
```

Linux x64 (Debian/Ubuntu packages; WebKit and GTK are not needed):

```sh
sudo apt-get install build-essential pkg-config libasound2-dev libfreetype-dev \
  libfontconfig1-dev libx11-dev libxcomposite-dev libxcursor-dev libxext-dev \
  libxinerama-dev libxrandr-dev libxrender-dev libxi-dev libgl1-mesa-dev libcurl4-openssl-dev
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build --config Release --parallel --target StagMotionBands_VST3 StagMotionBands_Standalone
```

Every platform writes its plug-ins to `build/StagMotionBands_artefacts/Release/`.

GitHub Actions (`.github/workflows/build.yml`) builds and runs the smoke tests on every
push and pull request for macOS universal, macOS Intel (native x86_64 test run), Windows
x64 and Linux x64 (tests under `xvfb-run`). The macOS job also checks with `lipo` that
every binary contains both architectures. The plug-ins are uploaded as the workflow
artifacts `StagMotionBands-macOS-universal`, `StagMotionBands-Windows-x64` and
`StagMotionBands-Linux-x64`. Extract the `.tar.gz` inside the download to preserve
executable permissions. These builds are unsigned and not notarised, so expect
Gatekeeper warnings on macOS (remove the quarantine attribute or allow the plug-in in
System Settings) and SmartScreen warnings on Windows.

## Licensing

Default builds and public CI artifacts without a configured activation endpoint are
developer builds with no license gate, not customer downloads. Licensed builds sell
through Polar: the website issues a perpetual Motion Bands license key (separate from
Limiter's), and the plug-in talks only to the Stag activation API, never to Polar
directly. No provider credentials or catalog IDs are compiled into the plug-in.

Configure a licensed build with the environment (`sandbox` or `production`) and the
HTTPS base of the matching Stag activation API (no trailing slash). Configuration
fails if either is missing or invalid:

```sh
cmake -S . -B cmake-build-licensed -DCMAKE_BUILD_TYPE=Release \
  -DSTAG_LICENSING_ENABLED=ON -DSTAG_LICENSE_ENVIRONMENT=sandbox \
  -DSTAG_ACTIVATION_URL=https://stag-audio-website-preview.vercel.app/api/v1/activation
cmake --build cmake-build-licensed --config Release --parallel
```

Use the architecture or generator options above for the target platform. Setting the
`STAG_ACTIVATION_URL` GitHub repository variable opts the workflow into licensed
artifacts, built for `sandbox` unless the optional `STAG_LICENSE_ENVIRONMENT` variable
says otherwise. Both are public configuration, not credentials. Production customer
downloads come only from the release procedure below.

Copy the key from **My tools**, open **License…**, and activate online once. The
plug-in posts to `<STAG_ACTIVATION_URL>/activate` and stores the result in
`Stag Audio/Motion Bands/activation-v2-<environment>.json` under Application Support
(macOS), AppData (Windows) or `$XDG_DATA_HOME` / `~/.local/share` (Linux). The same OS
user shares one slot across AU, VST3 and Standalone; a key has three slots total across
operating systems. Activated builds reopen offline indefinitely. If an activation
times out or is still pending, retrying reuses the same attempt and never takes a second
slot. Deactivate online to reclaim a slot. Already activated offline installations
cannot see a refund or a remote reset.

## Release

Version 1.0.0 ships production-licensed builds (`STAG_LICENSING_ENABLED=ON`,
environment `production`, activation base `https://stag-audio.com/api/v1/activation`).
None of these values is a secret, and no Polar IDs are compiled in.

macOS universal (AU, VST3, Standalone) is built on a release Mac with a
`Developer ID Application` identity in the keychain and a notarytool keychain profile
(`xcrun notarytool store-credentials stag-notary`):

```sh
scripts/release-macos.sh dist/release
```

The script refuses to run when the identity or notary profile is missing. It
configures a fresh `cmake-build-release-macos/` (Release, `arm64;x86_64`, macOS 11.0),
signs each bundle inner-first with hardened runtime and a secure timestamp (the
Standalone gets `scripts/Standalone.entitlements` for audio input), verifies the
signatures and both architectures, notarizes, staples every bundle, re-zips with `ditto`
and re-checks the extracted archive (`codesign --verify --strict`, `stapler validate`,
`spctl -a -t exec` for the app). It writes `Stag-Motion-Bands-1.0.0-Mac.zip` and
`Stag-Motion-Bands-1.0.0-Mac.json`, a website manifest entry with bytes and SHA-256.
Overrides: `STAG_SIGN_IDENTITY` (name or SHA-1) and `STAG_NOTARY_PROFILE`.

Windows x64 and Linux x64 (VST3, Standalone) come from the manually triggered
**Release (production)** workflow (`.github/workflows/release.yml`). Each job builds
and tests a production-licensed Release and uploads an artifact containing
`Stag-Motion-Bands-1.0.0-Windows-x64.zip` or `Stag-Motion-Bands-1.0.0-Linux-x64.zip` plus
its manifest entry JSON. GitHub wraps artifacts in its own ZIP; upload the inner
`.zip`, whose bytes and SHA-256 match the JSON. The Linux ZIP stores POSIX permissions,
so `unzip` keeps the standalone executable bit. Windows and Linux builds are unsigned.

Add the JSON entries to the website's `releases/production.json` and upload the ZIPs
with the website's `scripts/upload-releases.mjs <dir> motion-bands`.

## Test

The processor smoke suite exercises tempo mapping, every effect/waveform combination,
state restoration, mute behavior, band settings following add/remove, a flat crossover
sum, host blocks larger than announced, click-free edits, frequency-shifter image
rejection, synced LFOs following the host position, the envelope window and release
timing, a steady envelope on low tones, transient response to hits,
a tail length that covers the longest feedback ring, and dragging the right crossover
when automation has left them unsorted:

```sh
cmake --build build --config Release --target StagMotionBandsTests StagMotionBandsLicenseTests -j 4
ctest --test-dir build -C Release --output-on-failure
```

When the plug-in is hosted in a DAW, sync mode follows the host playhead tempo, and while
the transport plays a synced LFO is locked to the host's beat position (unless MIDI
retrigger is on, which then sets the phase). The standalone target uses a 120 BPM
fallback because it has no DAW transport.
