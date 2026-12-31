# HMH AudioSync native driver 1.0

This is a local development build. The package contains only HMHAudioSync.driver under /Library/Audio/Plug-Ins/HAL. It has no install scripts. Building, checking, extracting or opening the mixer does not install it. The driver bundle is ad hoc signed. The installer has no Developer ID signature or notarization. Keep macOS security protections enabled.

## Test without installing

Run `make nativecheck` to load the compiled plug-in into a standalone test host. The host exercises the driver interface and supplies its controls to the production controller through a test port. This validates the plug-in and the controller independently of macOS HAL registration, keyboard input and Control Center. Run `make driverpkg` to build a nonrelocatable installer. The package should contain only the driver bundle and its code signature.

## Optional future device test

1. Pause playback. Note the physical output and switch back to it before stopping sync. Never install during a call. Installation requires an administrator and the local build may be rejected by macOS.
2. If installed, check the Mac tab for **Native driver available**. If the device has not appeared, save work and restart the Mac at a convenient time. The old aggregate may share the name. With sync stopped and a physical output selected, **Remove Mac Output** can remove the idle legacy aggregate if desired. That control cannot remove the driver.
3. With playback paused, choose physical speakers in the mixer, start sync and manually select HMH AudioSync in Sound. Look for **Mac volume linked**. Lower the system level before playback. Confirm the Mac slider, keyboard volume and mute change the mixer. Change the mixer master in reverse and confirm the system control follows. Check room gains, switching away, reconnecting and wake. Running `.build/systemcheck` inspects the driver's standard control aliases without writing anything.
4. To stop using the driver, return to a physical device first. Stop sync and quit. If removal is needed, an administrator can remove only /Library/Audio/Plug-Ins/HAL/HMHAudioSync.driver and restart the Mac. Existing BlackHole and other devices should remain untouched.

Reference: [Apple Audio Server Driver Plug-in](https://developer.apple.com/documentation/coreaudio/creating-an-audio-server-driver-plug-in).
