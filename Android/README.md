# HMH Audio Receive · Android

**Current release 1.0.0** · Android 8.0+ (API 26) · package `site.howlader.receive` · compatible with HMH AudioSync 2.8.

## ফোনে চালানো

১. এই ফোল্ডারের `releases/v1.0.0/HMH-Audio-Receive-1.0.0.apk` ফাইলটি ফোনে নিন। শুধু যাচাই করা নিজের APK ব্যবহার করুন। এই অ্যাপে মাইকের অনুমতি লাগে না।

২. Mac এবং ফোন একই ব্যক্তিগত নেটওয়ার্কে রাখুন। HMH AudioSync → Mac → Android · HMH Audio Receive-এ টিক দিন। Local Network অনুমতি চাইলে দিন। ফোনে নাম দিন। Find Mac চাপুন। খুঁজে না পেলে Mac-এ দেখানো IP লিখুন। Mac-এর কোড দিয়ে Connect করুন। কাউকে কোড দেবেন না।

৩. Mac-এর Outputs থেকে ফোনে টিক দিন। ভলিউম কমিয়ে Start Sync চালান। দ্বিতীয় ফোনেও একই কোড দিয়ে যুক্ত হন। ফোনের Volume ও Mute this phone শুধু সেই ফোনে কাজ করে। শুধু মাইক শুনতে Outputs থেকে ইনপুট বেছে Input Monitor ব্যবহার করা যায়।

৪. ফোনে Disconnect চাপুন অথবা Mac ট্যাবে সার্ভারের টিক তুলে দিন। সার্ভার আবার চালু করলে নতুন কোড লাগবে। পুরোনো রুট সেভ থাকে। শেয়ার করা কোড সেই সেশনের সব রিসিভারের জন্য প্রযোজ্য। অচেনা ডিভাইস দেখলে শেয়ারিং বন্ধ করুন।

## Project layout

- `src/site/howlader/receive/MainActivity.java` handles discovery, pairing and local controls.
- `Playback.java` owns the media foreground service, reconnect attempts, focus and AudioTrack.
- `Wire.java` is also used in the Java/Swift loopback test. `tests/PairTest.java` runs against the Mac test server.
- `AndroidManifest.xml`, `res/` and `build.sh` make an installable APK. No Gradle or third-party libraries are required.
- `releases/v<versionName>/` holds the signed APK and SHA-256 file. Build and signing folders are intentionally ignored by Git.

## Build on Apple Silicon

Install a JDK, Android SDK platform, Build Tools and the standard macOS zip, shasum and openssl commands. Tested with JDK 26, SDK android-37.0, Build Tools 36.0.0. Override ANDROID_HOME, ANDROID_PLATFORM and BUILD_TOOLS as needed. From this folder run

```sh
./build.sh
(cd releases/v1.0.0 && shasum -a 256 -c SHA256SUMS)
```

Increase both versionCode and versionName in the manifest before a new public release. Keep the same package and signing identity for updates. **Privately back up the entire hidden .signing folder in encrypted storage.** It holds the local key and password. Anyone with both can sign updates. Never commit, send, archive publicly or publish this folder. The script generates an identity when neither file exists. A fresh machine without the backup creates an incompatible identity. The APK and source ZIPs contain no private signing material.

Run `make phonecheck` in the parent Mac project to exercise both implementations without playing through physical devices. See the parent release guide and test report for the device checklist.

## Stream format and limitations

Bonjour service `_hmhsync._tcp`, TCP 47727. The Mac starts with an ephemeral 28-character pairing secret, a fresh connection challenge and an HMAC-SHA256-derived key. AES-GCM protects the hello and audio blocks. No cloud service. The shared pairing secret is a bearer credential. Device IDs are for saved routing, not individual identity verification. No independent security audit or forward secrecy claim. Use only on trusted LANs.

48 kHz stereo PCM16, 480 frames per packet. Active bandwidth is about 1.56 Mbit/s per phone before TCP overhead. Phone playback prebuffers about 60 ms and bounds app-side backlog. Playback and network latency vary. Use the Mac delay controls and measure actual speakers. This first version does not lock Android hardware clocks to a common presentation timestamp. Android's battery policy, AP isolation, VPNs, congested Wi-Fi and network permission settings may affect discovery or playback.
