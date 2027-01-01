# HMH AudioSync 2.9.2

Play Mac audio on multiple speakers and Android phones. Adjust volume and delay per output, or route individual apps to different destinations.

**[Latest release · v2.9.2](https://github.com/howlader-mehedi-hasan/HMH-AudioSync-mac/releases/latest)** · [All versions](https://github.com/howlader-mehedi-hasan/HMH-AudioSync-mac/releases) · [বাংলা গাইড ডাউনলোড](https://github.com/howlader-mehedi-hasan/HMH-AudioSync-mac/releases/download/v2.9.2/Guide-BN.html) · [Checksums](https://github.com/howlader-mehedi-hasan/HMH-AudioSync-mac/releases/download/v2.9.2/SHA256SUMS)

| Download | Use |
| --- | --- |
| [HMH AudioSync 2.9.2 for Mac](https://github.com/howlader-mehedi-hasan/HMH-AudioSync-mac/releases/download/v2.9.2/HMH-AudioSync-Mac.zip) | Unzip on Apple Silicon, macOS 14.2 or later. Choose outputs and press **Start Sync**. Enable **Mac → Open at Login** for automatic sync on subsequent launches. |
| [HMH Audio Receive 1.1.1 for Android](https://github.com/howlader-mehedi-hasan/HMH-AudioSync-mac/releases/download/v2.9.2/HMH-Audio-Receive-1.1.1.apk) | Install on Android 8 or later. Update over 1.1.0 to fix silent playback. |
| [Optional Mac driver 1.0](https://github.com/howlader-mehedi-hasan/HMH-AudioSync-mac/releases/download/v2.9.2/HMH-AudioSync-Driver.pkg) | Links the Mac volume keys and mute to Master. Skip if already installed. |
| [Complete source ZIP](https://github.com/howlader-mehedi-hasan/HMH-AudioSync-mac/releases/download/v2.9.2/HMH-AudioSync-Source.zip) | Mac, Android, driver, tests and build tools for this release. |

**Installation notice** — Local builds. The Mac app and driver use ad hoc signatures. The driver installer is unsigned. Neither is Apple-notarized. macOS may block them. Keep security protections enabled. Before stopping sync or quitting, switch Sound back to a physical output if the HMH driver is selected.

**Source** · [Mac](Sources/) · [Android](Android/) · [Driver](Driver/) · [Tests](Tests/) · [Build tools](Tools/) · [রিলিজ নির্দেশিকা](RELEASES-BN.md)

## Overview

A local Apple Silicon menu bar mixer for macOS 14.2 or newer. Tested on the target Mac mini M4 with macOS 27.3.1. The interface uses SwiftUI and AppKit. The real-time callbacks use C++20 and a C bridge. The ordinary mixer needs no driver or network. System volume linking requires the separate native output driver. The older aggregate uses BlackHole 2ch.

[বাংলা ব্যবহার নির্দেশিকা](Resources/Guide-BN.html) · [Test report](TEST-REPORT.md)

## Start and check playback

Each launch opens a Bengali tutorial. Choose **মিক্সার খুলুন** to go directly to the mixer and **বাংলা গাইড** to resume. Closing the window keeps the process alive. To switch versions, pause playback, stop sync, quit the previous copy from the ellipsis menu and open version 2.9.2.

Standby saves settings. Input Monitor can run separately. Start Sync opens capture. **Live** displays the input before app gains, the strongest routed mix after app levels, and per-device buffer peaks after gain and processing. Only independently tapped apps have their own input meters. Assignment labels reflect configured routes. Frames alone do not establish audible playback or permanent permission. Re-Sync now also attempts a fresh capture handoff. Adjusting EQ, boost or balance activates the edited sound setting. Global bypass and independent device overrides still take precedence.

## Android phones and Input Monitor in 2.9

**Mac → Android · HMH Audio Receive** starts an opt-in local server. In the [Android receiver](Android/README.md), tap its name in Nearby Macs. On first pairing, match the digits and click Allow on the Mac. Both apps must be updated together. Select each paired phone in Outputs or assign apps independently. Use Forget to revoke one phone. Sleep and quitting shut it down. Stop Sync stops playback and leaves the listener available. No AudioRelay, BlackHole, cloud account or new driver is needed for phone playback.

A separate software output renders each phone from the same room timeline, off the hardware callbacks. Network delivery uses authenticated encrypted frames. Use a trusted LAN. Each receiver needs initial approval. Never approve an unexpected request. A phone starts with a 95 ms latency estimate. Measure and adjust delay for the actual room. Independent phone hardware and variable Wi-Fi delay prevent a guarantee of sample-accurate synchrony.

**Outputs → Choose input… → Input Monitor** monitors a compatible input through checked outputs including selected phones. It uses the first stereo pair or duplicates mono. Lower Master and start with headphones to avoid feedback. The separate input path uses master and room gain, mute and delay, its own gain ramp and peak limiter. App routes, app DSP and effects are not applied to this input. Enable it explicitly after setup. It is never automatically armed on launch. No microphone samples are stored.

See the [roadmap](ROADMAP-BN.md) and [local packaging and GitHub release guide](RELEASES-BN.md). Run `make discoverycheck phonecheck` for the Swift server and actual Java decoder with two independent loopback streams.

## New controls in 2.7

- **Apps → Routing Matrix** in the detailed window edits the same per-app routes as the compact picker. The first edit copies the default selection. Dots show per-app contributions to each destination before output gain and DSP. **Why silent?** uses input activity, route assignments, mute, Solo and output peaks.
- **Scenes** saves room and app settings, effects and manual delay. Recall preserves current master volume and mute, calibration, aliases and private locks. **Undo scene change** is session-only. **Solo** isolates one app or output temporarily without overwriting saved settings.
- **Private** pins an app to an explicitly chosen stereo Bluetooth, USB or wired endpoint. Verify the selected device is really a headset. Locks take precedence even in All apps mode. This protection depends on an active capture session and is lost if capture stops.
- **Auto Duck** uses post-app-gain audio from Priority sources on each destination to reduce Lower music sources on that destination by about 12 dB. The envelope has an 18 ms attack, 250 ms hold and 420 ms release. It detects audio activity, including notifications.
- Star an app and use **Scenes → Save & manage scenes…** to assign global ⌃⌥⌘1 through ⌃⌥⌘9 to favorite mutes or scene changes. Keys are opt-in. No keyboard event monitor is used.
- **Live → Sync check** shows the last two applied measurements and completed verification gaps. **Mac → Open at Login** registers the main app only after an explicit toggle. If macOS requires approval, use **Open Login Items…**. With approval, each fresh launch (including a manual launch) starts sync using saved outputs and app routes. A saved Bluetooth group can connect later. Stop Sync cancels the wait. With login disabled or approval pending, press Start Sync manually. Changing the login option does not start playback in an already open app. Input Monitor and the Android server remain opt-in.
- Store scenes, favorite names, shortcut assignments and measurements in the local AudioSync.library preferences entry. The existing AudioSync.mix entry stays compatible through optional fields.

## Native master volume

Version 2.6 adds a separate output-only Core Audio AudioServerPlugIn for Apple Silicon, built from Driver/AudioSync.cpp. It exposes one virtual stereo Float32 48 kHz output, a monotonic 512-frame timing period, a master volume control and a mute control. This endpoint is eligible to be selected as the default by the user. It does not select itself, intercept keys, capture input, retain audio or store a loopback stream. AudioSync must be running with sync active for playback. Process taps collect the audio upstream. Only the mixer applies master gain.

The controller follows the native device only while its exact UID is the default. It reads the current system level and mute at attachment, listens for control changes, checks for missed updates, and writes only changed master fields. A physical output, the older aggregate and each room volume remain independent. A switch away detaches the link. The interrupted link also detaches during sleep. **Mac volume linked** means the app can read the controls. It does not guarantee audible playback.

Build with `make driverpkg` to produce `.build/HMH-AudioSync-Driver.pkg` and `.build/HMHAudioSync.driver`. This command installs nothing. The app and driver are locally ad hoc signed. The installer is unsigned and is not notarized. No system service is restarted by the package. See [the Bengali guide](Resources/Guide-BN.html) and [driver verification notes](Driver/README.md). The ordinary app is usable without the driver.

## Checked group and saved app routes

**Start Sync** plays the checked group. **Start App Mix** indicates app-specific routing. The master panel identifies overrides and offers **Use all checked outputs**. That action suspends per-app destination restrictions except for explicitly locked Private outputs. Gain and mute stay in place. **App routes** restores saved destinations. Mode changes reuse the tap layout when the client list is identical. Live reports unmuted, checked devices with no signal when another output has audio.

On the first upgrade, if every saved explicit route is nonempty and contained in the currently checked, connected group, and a route excludes some of those outputs, the mixer opens in All apps mode. Explicitly silent, disconnected or outside-group routes prevent this migration. Without approved Open at Login, launches start in standby. Starting sync or editing settings saves the mode so later explicit changes are respected.

## Menu bar and Mac output

Click the waveform for a compact mixer. Use the diagonal arrows to expand the current tab to full screen or **… → Open Mixer Window** for the windowed mixer. Right-click or Control-click the waveform for the same menu as **…**. Both views share one controller. Dismissing the popover or closing the window leaves audio running.

The **Mac** tab also manages a legacy persistent public aggregate called HMH AudioSync. It is backed only by an existing idle BlackHole 2ch device. The mixer lists this aggregate as information only. BlackHole can be explicitly selected as a virtual destination. The existing process taps still capture and route each application before the sink. The mixer does not read the loopback input a second time. Other software using the loopback input may receive audio sent to this device.

Select physical speakers and start sync before optionally choosing HMH AudioSync under macOS Sound → Output. **Switch back to the previous physical device before stopping or quitting. Without a running mixer this virtual output can be silent.** No default-device writes occur. Use **Mac → Remove Mac Output…** after switching away and stopping use to remove only the managed aggregate. Adding and removing are explicit actions.

## Select outputs

Connect Bluetooth speakers in macOS or plug in a display (HDMI / DisplayPort), USB audio device, or 3.5 mm headphones / line out. Pick any combination in **Outputs** and choose **Start Sync**. New devices start unchecked. Each output has its own volume, mute, test tone, name, and delay. Saved Bluetooth groups from 1.0 continue to work. Only selected outputs rejoin automatically during a session. Bluetooth pairing and the macOS default output remain under system control.

**Online** shows non-hidden registered Core Audio outputs before saved **Offline** entries. This includes built-in speakers with a distinct logical identity from the 3.5 mm jack, AirPlay when exposed by HAL, explicitly selected virtual outputs, other output transports and public audio groups. Private mixer devices and input-only clients are omitted. Device names track HAL changes while room aliases are retained. Unavailable or unverified groups and the mixer’s own published output are informational only. In the compact mixer click a name or its adjustment icon for the full controls.

**Select speakers** excludes virtual and aggregate destinations. Choosing a group unchecks its members and vice versa. A conflicting app-specific group and member cannot be opened together. **All apps** temporarily bypasses saved destination overrides, including empty routes, while retaining private locks, app gain and mute. **App routes** restores them. If there are no overrides all sources already follow the selected group. Selection changes can briefly interrupt playback while streams reopen. The last deselection holds capture silent until an output returns or sync stops.

## App destinations

Use **Apps → Output** to choose one or more destinations by stable device UID. **Default** uses the checkboxes under **Outputs**. An explicit empty set means silence. An offline target never becomes a default route. Available explicit outputs are opened alongside the default group and share its clock, gain, calibration and per-device DSP. The UI keeps saved routes editable when apps are closed. Reset on an app clears both level and route. Reset all app levels leaves routes intact.

While any explicit route is saved, every identified active app gets its own stereo pair even at unity gain. The residual pair is suppressed, so a just-launched or unidentified client cannot play through another output during discovery. Short-lived sounds may be missed. Each output has a separate three-second ring and a common frame timeline. A changed destination drops old queued samples and filter history. Switching physical outputs may briefly interrupt playback. If all destinations disappear the muted tap is retained during sync. Stop, quit, loss of capture permission or failure to start the engine can restore macOS playback. This is playback routing only and does not change the call microphone.

## App mixer and sound

**Apps** discovers Core Audio clients, groups helpers by their enclosing bundle and stores levels locally. Each identified playing app gets its own stereo tap and pre-gain meter, even at 100%. A residual tap excludes those processes and AudioSync. One private aggregate clocks the pairs. Its order and format are checked before use. Live replacements warm up without writing, then take over the single input timeline. Existing stems ramp changes over 8 ms. With no explicit routes, new clients can play through the residual until discovery and handoff. Protected audio, unidentifiable clients and shared browser processes limit separation. Run `.build/probe --apps` to check discovery counts without starting capture.

**Sound** offers a global default and per-output overrides. Processing defaults to bypass. EQ and bass coefficients are computed outside the callback. Each output uses its own rate, state, stereo-linked peak limiter and a 12 ms transition when settings change. Music, Movie, Voice and Night are starting curves. Night lowers the sample peak ceiling from 0.98 to 0.32 while the preset curve and boost remain unchanged. The optional stereo headphone simulation uses opposite-ear filtering and short reflections. The direct path has no extra queue. Test and calibration tones bypass these effects. No driver, network service or sound menu changes are required.

## Build and run

Use Apple Command Line Tools on a Mac with Apple Silicon. Quit the running app before replacing its bundle.

```sh
make app
open "dist/HMH AudioSync.app"
```

This signs a local build ad hoc. Rebuilding or moving the bundle may require granting the macOS audio permissions again. There is no Developer ID or notarization for distribution. Reopen the mixer by clicking the waveform in the menu bar. Use the ellipsis menu to quit. The app preserves the previous speaker selection across launches.

## Diagnostics

The optional `.build/tapcheck --system --clocks` requires an idle published virtual device and Bluetooth plus another stereo output. It exercises a generated app against real Core Audio callback timing for available Bluetooth, HDMI and built-in stereo hardware. The callbacks zero the device buffers and render exclusively into scratch memory. It measures software routing before the physical output. Run with sync stopped. The tool does not capture user playback or set a system default.

Use `make .build/systemcheck` and `.build/systemcheck` to inspect the public output. The optional `--add` flag creates it if absent. Quit AudioSync for the isolated tap checks. Use `.build/tapcheck --system` to exercise the new public output when idle and unselected. For an optional live test of the backing device, run `make .build/tapcheck` then `.build/tapcheck` with an existing idle, non-default BlackHole 2ch test sink. The diagnostic taps only its own two generated child streams and renders into memory. It never selects an output in macOS or installs a driver. It exercises Core Audio and the production renderer independently of the GUI's permission and hardware playback. The normal test suite does not run this probe.

```sh
make check
.build/rendertests --long
make .build/probe .build/routecheck
.build/probe --group
.build/routecheck
.build/routecheck --separate
```

The first two commands use simulated devices and generated samples, including two hours of simulated clock drift in the long run. Running `.build/probe` alone reads the device list and checks PCM formats. With `--group` it also creates and drops a private device for multiple outputs. The routing checks open silent streams. Use `.build/routecheck --idle-speakers --separate` for idle non-default Bluetooth, internal and HDMI devices only. The `--idle` variant substitutes BlackHole 2ch for Bluetooth. Both idle modes suppress tones. Run them with the mixer stopped. Add `--tones` only for a brief audible channel check.

For an external test of the system tap, start sync, lower speaker volume and run the following commands. Check for a waveform beside each unmuted output. Confirm sound at the physical speakers separately.

```sh
swift -module-cache-path .build/modules Tools/TestSignal.swift
afplay .build/test-signal.wav
```

## Routing and limits

The global process tap excludes this app and suppresses the original signal while being read. It feeds the in-memory stereo timeline. Output callbacks read a shared timeline with a 120 ms queue, linear sample-rate conversion and independent gain and delay. The private output aggregate uses the first selected available device as its clock. Groups with a built-in jack, different active rates or failed aggregate routing use independent callbacks with bounded clock correction. The renderer uses the preferred stereo channels for multichannel devices (fallback 1/2), clears unused channels and downmixes mono. It requires Float32 PCM streams. AudioSync respects the current physical rates so it does not force a change to Audio MIDI Setup.

The microphone wizard uses a USB or built-in input in short capture windows. It correlates three chirps against the microphone signal and refuses measurements with more than 10 ms of variation. Apply saves one compatible group of room measurements. Verify performs a second walk with the new delays enabled. The user must carry the same microphone between listening positions. Changes in Bluetooth buffering or room position may require repeating this step.

The app stores group IDs, aliases, volume, mute, microphone choice and timing locally in UserDefaults. It does not store captured audio. TestSignal.swift produces only a generated test file. Bluetooth pairing remains in macOS. Protected media and exclusive device routing may prevent capture. AudioSync does not control speaker hardware volume. It registers only your chosen shortcuts.
