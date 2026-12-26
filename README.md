# HMH AudioSync

A local Apple Silicon menu bar mixer for macOS 14.2 or newer. Tested on the target Mac mini M4 with macOS 27.3.1. The interface uses SwiftUI and AppKit. The real-time callbacks use C++20 and a C bridge. No package downloads, virtual audio drivers or cloud services are needed.

[বাংলা ব্যবহার নির্দেশিকা](Resources/Guide-BN.html) · [Test report](TEST-REPORT.md)

## Build and run

Use Apple Command Line Tools on a Mac with Apple Silicon. Quit the running app before replacing its bundle.

```sh
make app
open "dist/HMH AudioSync.app"
```

This signs a local build ad hoc. Rebuilding or moving the bundle may require granting the macOS audio permissions again. There is no Developer ID or notarization for distribution. Reopen the mixer by clicking the waveform in the menu bar. Use the ellipsis menu to quit. The app launches in standby, preserving the previous speaker selection.

## Diagnostics

```sh
make check
.build/rendertests --long
make .build/probe .build/routecheck
.build/probe --group
.build/routecheck
.build/routecheck --separate
```

The first two commands use generated samples, including two hours of simulated clock drift in the long run. The probe creates and drops a private device without changing the default output. The routing checks use all connected Bluetooth outputs and open silent streams for a few seconds. Run them with the mixer stopped. Add `--tones` only for a brief audible channel check.

For an external test of the system tap, start sync, lower speaker volume and run the following commands. Check for a waveform beside each unmuted output. Confirm sound at the physical speakers separately.

```sh
swift -module-cache-path .build/modules Tools/TestSignal.swift
afplay .build/test-signal.wav
```

## Routing and limits

The global process tap excludes this app and suppresses the original signal while being read. It feeds a three-second stereo ring in RAM. Output callbacks read a shared timeline with a 120 ms queue, linear sample-rate conversion and independent gain and delay. The private output aggregate uses the first selected available device as its clock. Devices with different active rates or failed aggregate routing use independent callbacks with bounded clock correction. AudioSync respects the current physical rates so it does not force a change to Audio MIDI Setup.

The microphone wizard uses a USB or built-in input in short capture windows. It correlates three chirps against the microphone signal and refuses measurements with more than 10 ms of variation. Apply saves one compatible group of room measurements. Verify performs a second walk with the new delays enabled. The user must carry the same microphone between listening positions. Changes in Bluetooth buffering or room position may require repeating this step.

The app stores group IDs, aliases, volume, mute, microphone choice and timing locally in UserDefaults. It does not store captured audio. TestSignal.swift produces only a generated test file. Bluetooth pairing remains in macOS. Protected media and exclusive device routing may prevent capture. AudioSync does not control speaker hardware volume or intercept the keyboard.
