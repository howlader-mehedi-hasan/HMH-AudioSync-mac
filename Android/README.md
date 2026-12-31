# HMH Audio Receive · Android

**Current release 1.1.1** · Android 8.0+ (API 26) · package `site.howlader.receive` · compatible with HMH AudioSync 2.9.

[প্লেব্যাক সংশোধন ও নতুন পরীক্ষার ফল](PLAYBACK-FIX-BN.md)

## ফোনে চালানো

১. এই ফোল্ডারের `releases/v1.1.1/HMH-Audio-Receive-1.1.1.apk` ফাইলটি ফোনে নিন। শুধু যাচাই করা নিজের APK ব্যবহার করুন। এই অ্যাপে মাইকের অনুমতি লাগে না।

২. Mac এবং ফোন একই ব্যক্তিগত নেটওয়ার্কে রাখুন। HMH AudioSync → Mac → Android · HMH Audio Receive-এ টিক দিন। ফোনে Nearby Macs থেকে Mac-এর নাম চাপুন। প্রথমবার দুই স্ক্রিনে একই ছয় অঙ্ক দেখে Mac-এ Allow চাপুন। কোনো কোড টাইপ করতে হয় না। অচেনা অনুরোধে Decline চাপুন।

৩. Mac-এর Outputs থেকে ফোনে টিক দিন। ভলিউম কমিয়ে Start Sync চালান। দ্বিতীয় ফোনের জন্যও একবার অনুমোদন দিন। ফোনের Volume ও Mute this phone শুধু সেই ফোনে কাজ করে।

৪. ফোনে Disconnect চাপুন অথবা Mac ট্যাবে সার্ভারের টিক তুলে দিন। সার্ভার আবার চালু করলে পরিচিত Mac-এ এক ট্যাপে যুক্ত হওয়া যায়। আগের রুট সেভ থাকে। Mac-এ Forget দিয়ে ফোনের অনুমতি প্রত্যাহার করুন।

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
(cd releases/v1.1.1 && shasum -a 256 -c SHA256SUMS)
```

Increase both versionCode and versionName in the manifest before a new public release. Keep the same package and signing identity for updates. **Privately back up the entire hidden .signing folder in encrypted storage.** It holds the local key and password. Anyone with both can sign updates. Never commit, send, archive publicly or publish this folder. The script generates an identity when neither file exists. A fresh machine without the backup creates an incompatible identity. The APK and source ZIPs contain no private signing material.

Run `make receivercheck phonecheck` in the parent Mac project to exercise both implementations without playing through physical devices. See the parent release guide and test report for the device checklist.

## Stream format and limitations

Bonjour service _hmhsync._tcp, TCP 47727. Nearby.java uses Android NSD and a local UDP request on port 47728 with a fresh nonce. On the same subnet the last address is also queried. Mac 2.9 and Android 1.1 use app-local P-256 identities, a fresh challenge and HKDF-SHA256 with separate roles. AES-GCM authenticates the phone hello and audio blocks. Check the displayed digits on both screens before accepting. The Mac stores approved public key fingerprints. The phone remembers the Mac fingerprint after its first authenticated frame. Use a trusted LAN. No independent security audit or forward secrecy claim.

48 kHz stereo PCM16, 480 frames per packet. Active bandwidth is about 1.56 Mbit/s per phone before TCP overhead. The receiver feeds the native buffer until it is ready and checks playback head progress. Playback and network latency vary. Use the Mac delay controls and measure actual speakers. This first version does not lock Android hardware clocks to a common presentation timestamp. Android's battery policy, AP isolation, VPNs, congested Wi-Fi and network permission settings may affect discovery or playback.
