# HMH AudioSync 2.9.2 · Open at Login

লোকাল বিল্ড। Android 1.1.1 ও ড্রাইভার 1.0 অপরিবর্তিত।

## স্বয়ংক্রিয় যাচাই

`make check`-এ ৪৭টি PASS। এর মধ্যে চারটি নতুন গ্রুপে আসল মিক্সার কন্ট্রোলার, আলাদা টেস্ট সেটিংস, কৃত্রিম লগইন স্ট্যাটাস ও সিমুলেটেড আউটপুট ব্যবহার হয়েছে।

- লগইন বন্ধ, অনুমোদন বাকি, নিবন্ধন পাওয়া যায়নি অথবা কোনো আউটপুট সেভ করা নেই এমন অবস্থায় অটো-স্টার্ট হবে না। ম্যানুয়াল Start Sync কাজ করে।
- লগইন অনুমোদিত থাকলে সেভ করা স্পিকার ও ভলিউম ফিরে আসে। Stop Sync-এর পর স্ট্যাটাস রিফ্রেশ বা ঘুম থেকে ফেরায় সিঙ্ক নিজে শুরু হয় না।
- নির্বাচিত Bluetooth দেরিতে সংযুক্ত হলে অপেক্ষা করে। অন্য স্পিকার বেছে নেয় না। অপেক্ষায় Stop Sync বা Open at Login বন্ধ করলে তা বাতিল হয়।
- শুধু অ্যাপ রুট থাকলেও সিঙ্ক শুরু হয়। ক্যাপচার ব্যর্থ হলে ত্রুটি দেখিয়ে Standby-তে ফেরে। বারবার চেষ্টা করে না।

## বাস্তব Mac-এ যাচাই বাকি

১. পুরোনো অ্যাপ বন্ধ করে নতুনটি স্থায়ী জায়গায় রাখুন। আউটপুট বাছুন। ভলিউম কম রাখুন। Mac → Open at Login চালু করে প্রয়োজনে Login Items-এ অনুমোদন দিন।
২. লগআউট করার আগে কাজ সেভ করুন। আবার লগইন করে Sync active দেখুন। নির্বাচিত Bluetooth পরে যুক্ত করেও দেখুন।
৩. টিক তুলে অ্যাপটি Quit করুন। আবার খুললে Standby এবং Start Sync চাপলে Sync active দেখুন।

সিস্টেমের লগইন সেটিং বদলানো, বাস্তব লগআউট, মাইক চালু বা স্পিকারে শব্দ বাজিয়ে পরীক্ষা করা হয়নি।

---

# HMH Audio Receive 1.1.1 · Android প্লেব্যাক সংশোধন

Mac 2.9 আগেরটাই রাখুন। ফোনে 1.1.0 আনইনস্টল না করে 1.1.1 APK খুলে Update চাপুন। অ্যাপের স্বাক্ষর আগেরটির সঙ্গে মেলে। এই পরিবর্তন শুধু Android-এর জন্য।

## নতুন পরীক্ষা

১. ফোনের Media volume কম রাখুন। অ্যাপ খুলে Mac-এর নাম চাপুন। Mac → Outputs-এ ফোনে টিক দিয়ে Start Sync চালান। গান চালিয়ে ধীরে ভলিউম বাড়ান।
২. Playing-এর পাশে আউটপুটের নাম দেখুন। Bluetooth হেডসেট থাকলে Android সেদিকে অডিও পাঠাতে পারে। No signal দেখালে Mac-এর Test ব্যবহার করে ফোনের রুট ও মিউট দেখুন। Phone muted দেখালে Unmute this phone চাপুন ও ভলিউম দেখুন।
৩. তবুও শব্দ না পেলে ফোনের ওপরের স্ট্যাটাসটি জানাবেন।

## প্রমাণ

অডিও আউটপুট বন্ধ রাখা Android 17 ARM64 এমুলেটরে একই সার্ভার, Receiver এবং টেস্ট সিগন্যাল দিয়ে পুরোনো ও নতুন APK পরীক্ষা করা হয়েছে। অ্যাপ 1.1.0-তে AudioTrack-এর অবস্থা started হলেও AudioFlinger-এ ফ্রেম কাউন্টার ০ এবং ৫,৭৬০ ফ্রেমের মধ্যে ৫,২৮০ ফ্রেম আটকে ছিল। অ্যাপ তখন থেকেই পরের সব ব্লক বাদ দিচ্ছিল। আগের রিপোর্টে started যাচাইকে প্লেব্যাক নিশ্চিত হওয়া ধরে নেওয়া হয়েছিল। ওই পরীক্ষা যথেষ্ট ছিল না।

1.1.1 সরাসরি Android বাফারের খালি জায়গা অনুযায়ী ডেটা দেয়। সমর্থিত ডিভাইসে শুরুর থ্রেশহোল্ড ২,৮৮০ ফ্রেম পর্যন্ত রাখা হয়। স্ট্যাটাস প্লেব্যাক এগোচ্ছে কি না, মিউট, ইনপুট ও আউটপুট বিবেচনা করে। ফ্রেম থমকে গেলে প্লেয়ার সীমিতবার পুনরায় চালু হয়।

আগের অ্যাপের ওপর আপডেট দিয়ে একই এমুলেটরে AudioFlinger-এ ফ্রেম কাউন্টার ৯৩,৫৬৮ থেকে ১,৯১,৪৮৮ হয়েছে। পার্থক্য ৯৭,৯২০ ফ্রেম। দুই চ্যানেলের গেইন মিউট করলে শূন্য হয়েছে এবং আনমিউট করলে আবার ফিরেছে। Disconnect-এ সার্ভিস থেমেছে। make receivercheck-এ তিনটি পরীক্ষা পাস করেছে। বাস্তব ফোনে শব্দ ও সময়ের মিল শুনে নিশ্চিত করা বাকি।

[Android AudioTrack নথি](https://developer.android.com/reference/android/media/AudioTrack#getStartThresholdInFrames())


## পূর্ববর্তী ১.১.০ বিল্ডের রেকর্ড

# HMH AudioSync 2.9 ও HMH Audio Receive 1.1.0

দুই অ্যাপ একসঙ্গে আপডেট করুন। পুরোনো APK 1.0.0 ও Mac 2.8-এ কোডভিত্তিক পদ্ধতি ছিল। নতুন Android অ্যাপ পুরোনো সার্ভার দেখলে আপডেটের বার্তা দেয়। আগের সংস্করণগুলো আলাদা ফোল্ডারে রাখা হয়েছে।

## যাচাই

- `make check` সফল। ৪৩টি মিক্সার পরীক্ষা। `make phonecheck discoverycheck` সফল। ৩টি সংযোগ পরীক্ষা ও ১টি UDP পরীক্ষা। একই Mac-এ তৈরি টেস্ট অডিও ব্যবহার হয়েছে।
- লোকাল TCP-তে আসল Swift সার্ভার ও APK-এর Java Wire ক্লায়েন্টে প্রথমবার অনুমোদন, অনুরোধ প্রত্যাখ্যান, সেশনভেদে যাচাই সংখ্যা মিল, স্টেরিও সংকেত আলাদা রাখা, গেইন, পুনঃসংযোগ এবং Forget-এর পরে নতুন অনুমোদন প্রয়োজন হওয়া যাচাই হয়েছে। লুপব্যাক UDP-তে HMH প্রশ্নের সঠিক উত্তর এসেছে এবং ভিন্ন প্রশ্ন উপেক্ষা করা হয়েছে।
- Android ১৭ ARM64 এমুলেটরে ১.০.০-এর ওপর আপডেট ইনস্টল হয়েছে। APK-এর স্বাক্ষর v2 ও v3 এবং zipalign যাচাই হয়েছে। কাছের পুরোনো HMH সার্ভার ও কৃত্রিম Studio Mac একসঙ্গে ফোনের তালিকায় এসেছে। ফর্ম পূরণ করতে হয়নি। কৃত্রিম UDP ঘোষণার জন্য এমুলেটরে আলাদা পরীক্ষামূলক সহায়ক ছিল। সেই পরীক্ষার সার্ভারে TCP সংযোগ ADB reverse দিয়ে লোকালহোস্টে গেছে। প্রথম অনুমোদন কৃত্রিমভাবে দেওয়া হয়। দ্বিতীয়বার একই পরিচয়ে এক ট্যাপে যুক্ত হয়েছে। Android AudioTrack ৪৮ কিলোহার্টজ স্টেরিওতে চালু ছিল। Disconnect-এ সংযোগ ও মিডিয়া সার্ভিস বন্ধ হয়েছে। এমুলেটরের স্পিকারে শব্দ বন্ধ ছিল।
- Mac-এর অফস্ক্রিন প্রিভিউতে Outputs, Mac ও Guide ট্যাবের ট্রে, উইন্ডো ও বড় ভিউ মিলিয়ে ৯টি রেন্ডার হয়েছে। Mac-এর অ্যাপ Apple Silicon-এর জন্য স্থানীয়ভাবে স্বাক্ষরিত। Developer ID বা Apple notarization নেই। চালু থাকা Mac ২.৮, সিস্টেম আউটপুট, ড্রাইভার ও মাইকের সেটিংস পরিবর্তন করা হয়নি।

## সরাসরি যাচাই বাকি

বাস্তব ফোনের Wi-Fi-তে Mac ২.৯-এর Bonjour ও UDP বার্তা পৌঁছানো, তিন সেকেন্ডের লক্ষ্য, নেটওয়ার্ক পরিবর্তন, Mac-এর আসল Allow বোতাম ও অনুমতি, একাধিক বাস্তব ফোনে দীর্ঘক্ষণ শোনার সিঙ্ক এবং ছোট স্ক্রিনে সব ফন্ট সাইজ। অ্যাপের পরিচয় ও এনক্রিপশন স্বাধীন নিরাপত্তা নিরীক্ষা পায়নি। প্রথমবার সংখ্যা মেলানো ছাড়া অনুমতি দেবেন না। অচেনা ফোনে Decline দিন। Mac-এর Forget অনুমোদন প্রত্যাহার করে। সেভ করা রুট ও ডিলে অক্ষত থাকে।

## আগের বিল্ডের রেকর্ড

# HMH AudioSync 2.8 ও HMH Audio Receive 1.0.0

- Mac-এর Apple Silicon বিল্ডের স্থানীয় স্বাক্ষর যাচাই হয়েছে। macOS 14.2 বা পরবর্তী সংস্করণ লাগে। Apple Developer ID ও notarization নেই। Android 8 বা পরবর্তী সংস্করণের APK-তে v2 ও v3 স্বাক্ষর এবং zipalign যাচাই হয়েছে। Play Store প্রকাশ বা GitHub push করা হয়নি।
- make check-এ ৪৩টি PASS। নতুন Input Monitor পরীক্ষায় কৃত্রিম মনো ইনপুট, ২ গুণ গেইন, ৪৪.১ ও ৪৮ কিলোহার্টজ আউটপুট, আলাদা মিউট ও ডিলে, প্রথম স্টেরিও জোড়া, লিমিটার, মাইক অস্বীকৃতি, স্লিপ ও আনপ্লাগ রয়েছে। ব্যবহারকারীর মাইক রেকর্ড বা চালু করা হয়নি।
- make phonecheck-এ আরও ২টি PASS। একই Mac-এর লুপব্যাকে দুই Java ক্লায়েন্ট APK-এর Wire ক্লাস দিয়ে Swift সার্ভারের আলাদা সময়ের কৃত্রিম স্টেরিও টোন ডিকোড করেছে। গেইন, ভুল কোড প্রত্যাখ্যান, নিষ্ক্রিয় অবস্থার বার্তা, বিচ্ছিন্নতা, একই পরিচয়ে পুনঃসংযোগ এবং পৃথক রুট যাচাই হয়েছে।
- Android ১৭ ARM64 এমুলেটরে একই APK ইনস্টল হয়েছে। আলাদা লোকাল টেস্ট সার্ভার ও ADB reverse দিয়ে হাতে ঠিকানা ও কোড দেওয়ার পর AudioTrack ৪৮ কিলোহার্টজ স্টেরিওতে চালু হয়েছে। ভলিউম ও মিউটের UI বদলেছে। হোম স্ক্রিনে গেলেও মিডিয়া সার্ভিস চলেছে। Disconnect-এর পরে সার্ভিস ও সার্ভারের সংযোগ দুটোই থেমেছে। এমুলেটরের আসল সাউন্ড আউটপুট বন্ধ ছিল।
- Mac মিক্সারের কৃত্রিম ইনপুট নিয়ে ট্রে, উইন্ডো ও বড় ভিউতে Outputs, Mac এবং Guide-এর মোট ৯টি অফস্ক্রিন রেন্ডার পরীক্ষা হয়েছে। আসল ব্যবহারকারীর ২.৭ সেশন ও ডিফল্ট ড্রাইভার অপরিবর্তিত রাখা হয়েছে।
- **বাকি পরীক্ষা** — Mac-এর আসল অ্যাপে Local Network অনুমতি ও Bonjour Find Mac, বাস্তব Wi-Fi-তে একাধিক ফোন এবং স্পিকারের শব্দ ও দীর্ঘমেয়াদি সময়ের মিল, বাস্তব মাইকে Input Monitor, ফোনের লক স্ক্রিন, ব্যাটারি সেভার এবং মডেলভেদে বিলম্ব। নিরাপত্তার স্বাধীন নিরীক্ষা হয়নি। পরীক্ষার সংযোগে সাধারণ কৃত্রিম টোন ব্যবহার হয়েছে, ব্যবহারকারীর নিজস্ব অডিও নয়।

## বর্তমান মিক্সার পরীক্ষার ফল

```text
PASS: signed CFPlugIn factory, UID translation, stereo output-only default eligibility, volume and mute discovery
PASS: writable scalar/dB, mute, notifications, malformed sizes and nonfinite values
PASS: multi-client clock, frame period, no PCM rewrite or second gain
PASS: real plug-in to mixer via test host, 17 steps, reverse writes, mute, no echo, room ratio, detach/rejoin/sleep
PASS: simultaneous Chrome + Spotify on HDMI, Spotify on two speakers, isolated Zoom headphones, no residual
PASS: independent input, mix and rendered levels, mute response, rejected channel layout
PASS: per-room duck attack/hold/release, muted trigger, isolated contribution meters
PASS: hot routing drops stale data, unaffected outputs continue, isolated mute, hold, resize, default residual
PASS: simulated HDMI 48 kHz / Bluetooth 44.1 kHz incl. app mix, profiles, spatial, 104 ms correction, modeled gap 0.0000 ms
PASS: 44100 Hz, spatial 0/50/100%, other stereo output unchanged, same onset, opposite ear +16 frames
PASS: L/R isolation, Night peak ceiling and linked stereo ratio
PASS: 44100 Hz, 10 EQ centers +6 dB, bass shelf, +12 dB, linked peak <=0.98, zero-sample onset, dry bypass
PASS: 48000 Hz, spatial 0/50/100%, other stereo output unchanged, same onset, opposite ear +17 frames
PASS: L/R isolation, Night peak ceiling and linked stereo ratio
PASS: 48000 Hz, 10 EQ centers +6 dB, bass shelf, +12 dB, linked peak <=0.98, zero-sample onset, dry bypass
PASS: capture warmup, residual once, independent app levels, live mute swap
PASS: live mono input x2 gain on 48/44.1 kHz stereo outputs, independent levels, delay and mute
PASS: input monitor selects first stereo pair, linked peak limit, nonfinite rejection and invalidation
PASS: distinct stereo channels, volume ratio, mute, delay, room-specific chirps
PASS: preferred display channels, unused channels silent, adjacent mono/stereo and jack cutoff
PASS: 10 simulated seconds of 44.1/48 kHz drift, opposing 100 ppm clocks, <1 ms relative cursor error, no hard resets
PASS: unity app meters group helpers, exclude self and keep residual playback
PASS: v2.4 two-of-four route reproduced, upgraded, restored once, silent and offline routes preserved
PASS: Chrome helper and Spotify fixtures, self exclusion, close/rejoin and saved gain
PASS: guarded app isolation, simultaneous default group, no unassigned fallback during handoff
PASS: output chooser multi-select, stable saved IDs, closed rows, explicit silence and default reset
PASS: identity, saved group, reconnect, gain, mute, reported/measured/manual delays and persistence
PASS: 44100 Hz noisy reflection, 213 ms injected, 212.78911564625852 detected
PASS: 48000 Hz noisy reflection, 213 ms injected, 212.79166666666666 detected
PASS: rejected silence, noise-only and inconsistent pulses
PASS: system output readiness, selection, missing backing, modified aggregate, no self-routing
PASS: group/member exclusivity, hardware first and renamed output preserves custom alias
PASS: online then offline, independent built-in and jack keys, AirPlay, virtual, aggregate conflict, hidden/self filtering
PASS: physical outputs, preferred channels and v1.0 migration
PASS: guide entry, input/mix/output diagnostics, format and stall recovery, slider activation and explicit bypass
PASS: mixed controller settings, per-output gain/mute/delay/reset, master and saved routing
PASS: four profiles, saved balance, bypass, reconnect, unchanged measured delays
PASS: five concurrent outputs, uncheck all holds silence, one group with saved app route restoration
PASS: Input Monitor opt-in, standby without taps, checked destinations only, safe gain, master, unplug, sleep, denial
PASS: simulated Login Items approval, external change, unregistration and rejection
PASS: routing grid, private lock, scenes, solo, duck roles, favorites, shortcuts and sync history
PASS: explicit unity routing, unplug/rejoin, no fallback, offline wake, app PID replacement and live switch
PASS: simulated unplug, same-UID speaker switch, saved-only rejoin, sleep/wake, held audio and stop
```

## আগের সংস্করণের নথি

# HMH AudioSync 2.7 · ফাইনাল লোকাল বিল্ড

Apple Silicon, macOS 14.2 অথবা পরবর্তী সংস্করণ। অ্যাপটি স্থানীয়ভাবে ad hoc স্বাক্ষরিত। Developer ID অথবা notarization নেই।

- **স্বয়ংক্রিয় পরীক্ষা** — make check সফল। ৪০টি PASS। কৃত্রিম অ্যাপ, স্পিকার, সিগন্যাল ও সিস্টেম সেবা দিয়ে Routing Matrix, Undo, Auto Duck, Solo, Private, Scenes, Why silent, Favorites, শর্টকাটের অ্যাকশন, Sync check এবং Open at Login-এর অনুরোধ, অনুমোদন, বাতিল ও ব্যর্থতার পরীক্ষা হয়েছে। সিস্টেমে কোনো লগইন আইটেম যোগ বা পরিবর্তন করা হয়নি।
- **অডিও** — দুই আউটপুটে একই সংগীত সিগন্যালের মধ্যে একটির সঙ্গে Priority মিশিয়ে শুধু সেই আউটপুটে মাত্রা কমা এবং পরে আগের মাত্রায় ফেরা যাচাই হয়েছে। মেশানো সিগন্যাল ও ইনপুটের গন্তব্যভিত্তিক মিটার মেমরিতে পরীক্ষা হয়েছে। ৪৪.১ ও ৪৮ কিলোহার্টজের অনুকরণে ঘড়ি সংশোধন পরীক্ষা হয়েছে। বাস্তবে ঘরের স্পিকারে শোনা সময়ের ব্যবধান এই পরীক্ষা দিয়ে জানা যায় না।
- **মিক্সার** — আলাদা পরীক্ষামূলক কন্ট্রোলার দিয়ে ১৪টি অফস্ক্রিন ভিউ রেন্ডার হয়েছে। ৩৪৪ × ৪৫২ পয়েন্টের ট্রে, ৪৪০ × ৬৫২ উইন্ডো ও ১২৪০ × ৮২০ বড় ভিউ। শিরোনাম ও রাউটিং টেবিলের অবস্থান সংশোধনের পর আবার বিল্ড করে পরীক্ষা হয়েছে। প্রিভিউতে কৃত্রিম ডেটা ব্যবহার হয়েছে।
- **এই Mac-এ** — পড়ে যাচাই করার সময় আগের ২.৬ অ্যাপ চালু ছিল। নেটিভ ড্রাইভার ডিফল্ট এবং ভলিউম ও মিউট পরিবর্তনযোগ্য ছিল। টেস্ট হোস্টের ড্রাইভার ও ইনস্টল করা ড্রাইভারের এক্সিকিউটেবল একই। ড্রাইভার বদলানো হয়নি। নতুন অ্যাপ চালিয়ে পুরোনো সেশন ব্যাহত করা হয়নি।
- **যা সরাসরি পরীক্ষা হয়নি** — ২.৭-এ মেনুবারের বাস্তব মাউস ক্লিক, ফুলস্ক্রিনে প্রবেশ, গ্লোবাল শর্টকাট, Apple-এর লগইন অনুমোদন বা পরবর্তী লগইন, বাস্তব কল ও হেডসেট বিচ্ছিন্ন হওয়া এবং স্পিকারে শুনে সিঙ্ক। Private কেবল সচল অডিও ক্যাপচারের সময় প্রযোজ্য।

## স্বয়ংক্রিয় পরীক্ষার ফলাফল

```text
PASS: signed CFPlugIn factory, UID translation, stereo output-only default eligibility, volume and mute discovery
PASS: writable scalar/dB, mute, notifications, malformed sizes and nonfinite values
PASS: multi-client clock, frame period, no PCM rewrite or second gain
PASS: real plug-in to mixer via test host, 17 steps, reverse writes, mute, no echo, room ratio, detach/rejoin/sleep
PASS: simultaneous Chrome + Spotify on HDMI, Spotify on two speakers, isolated Zoom headphones, no residual
PASS: independent input, mix and rendered levels, mute response, rejected channel layout
PASS: per-room duck attack/hold/release, muted trigger, isolated contribution meters
PASS: hot routing drops stale data, unaffected outputs continue, isolated mute, hold, resize, default residual
PASS: simulated HDMI 48 kHz / Bluetooth 44.1 kHz incl. app mix, profiles, spatial, 104 ms correction, modeled gap 0.0000 ms
PASS: 44100 Hz, spatial 0/50/100%, other stereo output unchanged, same onset, opposite ear +16 frames
PASS: L/R isolation, Night peak ceiling and linked stereo ratio
PASS: 44100 Hz, 10 EQ centers +6 dB, bass shelf, +12 dB, linked peak <=0.98, zero-sample onset, dry bypass
PASS: 48000 Hz, spatial 0/50/100%, other stereo output unchanged, same onset, opposite ear +17 frames
PASS: L/R isolation, Night peak ceiling and linked stereo ratio
PASS: 48000 Hz, 10 EQ centers +6 dB, bass shelf, +12 dB, linked peak <=0.98, zero-sample onset, dry bypass
PASS: capture warmup, residual once, independent app levels, live mute swap
PASS: distinct stereo channels, volume ratio, mute, delay, room-specific chirps
PASS: preferred display channels, unused channels silent, adjacent mono/stereo and jack cutoff
PASS: 10 simulated seconds of 44.1/48 kHz drift, opposing 100 ppm clocks, <1 ms relative cursor error, no hard resets
PASS: unity app meters group helpers, exclude self and keep residual playback
PASS: v2.4 two-of-four route reproduced, upgraded, restored once, silent and offline routes preserved
PASS: Chrome helper and Spotify fixtures, self exclusion, close/rejoin and saved gain
PASS: guarded app isolation, simultaneous default group, no unassigned fallback during handoff
PASS: output chooser multi-select, stable saved IDs, closed rows, explicit silence and default reset
PASS: identity, saved group, reconnect, gain, mute, reported/measured/manual delays and persistence
PASS: 44100 Hz noisy reflection, 213 ms injected, 212.78911564625852 detected
PASS: 48000 Hz noisy reflection, 213 ms injected, 212.79166666666666 detected
PASS: rejected silence, noise-only and inconsistent pulses
PASS: system output readiness, selection, missing backing, modified aggregate, no self-routing
PASS: group/member exclusivity, hardware first and renamed output preserves custom alias
PASS: online then offline, independent built-in and jack keys, AirPlay, virtual, aggregate conflict, hidden/self filtering
PASS: physical outputs, preferred channels and v1.0 migration
PASS: guide entry, input/mix/output diagnostics, format and stall recovery, slider activation and explicit bypass
PASS: mixed controller settings, per-output gain/mute/delay/reset, master and saved routing
PASS: four profiles, saved balance, bypass, reconnect, unchanged measured delays
PASS: five concurrent outputs, uncheck all holds silence, one group with saved app route restoration
PASS: simulated Login Items approval, external change, unregistration and rejection
PASS: routing grid, private lock, scenes, solo, duck roles, favorites, shortcuts and sync history
PASS: explicit unity routing, unplug/rejoin, no fallback, offline wake, app PID replacement and live switch
PASS: simulated unplug, same-UID speaker switch, saved-only rejoin, sleep/wake, held audio and stop
```

---

# HMH AudioSync 2.6 · সিস্টেম ভলিউম ও মিউট

১ জানুয়ারি ২০২৭। কোনো ড্রাইভার ইনস্টল, অডিও সার্ভিস রিস্টার্ট, পুরোনো ডিভাইস অপসারণ, সিস্টেম ভলিউম পরিবর্তন বা ডিফল্ট পরিবর্তন করা হয়নি।

- **Mac-এ সরাসরি পর্যবেক্ষণ** — বর্তমান HMH AudioSync অ্যাগ্রিগেটে মাস্টার ও দুই চ্যানেলে ভলিউম, ভার্চুয়াল মেইন ভলিউম ও মিউট প্রপার্টি অনুপস্থিত। BlackHole 2ch ও Mac mini Speakers-এর মাস্টারে তিনটিই লেখা যায়।
- **নতুন ড্রাইভার** — তৈরি করা ইনস্টলারটি আলাদা ফোল্ডারে খুলে ড্রাইভারের স্থানীয় স্বাক্ষর ও প্যাকেজের ভেতরের ফাইল পরীক্ষা হয়েছে। আসল বাইনারি CFPlugIn টেস্ট হোস্টে লোড করে স্টেরিও ৪৮ kHz, ডিফল্ট আউটপুট হওয়ার যোগ্যতা, ইনপুট না থাকা, ভলিউম ও মিউট প্রপার্টি যাচাই হয়েছে। দুটি ক্লায়েন্টের ঘড়ি, রেঞ্জ, dB রূপান্তর, ভুল ইনপুট ও পরিবর্তনের নোটিফিকেশন পাস।
- **সংযোগ পরীক্ষা** — নিয়ন্ত্রিত টেস্ট হোস্টের মাধ্যমে একই বাইনারি ও অ্যাপের কন্ট্রোলার ব্যবহার করে ১৭টি ভলিউম ধাপ, মিউট, বিপরীত দিকে লেখা, সংযোগ বিচ্ছিন্ন ও পুনঃসংযোগ পরীক্ষা হয়েছে। ১০০ বার একই মান পড়লে অতিরিক্ত লেখা হয়নি। মাস্টার ৫০% ও স্পিকার ৮০% হলে ৪০% গেইন পাওয়া গেছে। অফস্ক্রিন প্রিভিউতে টেস্ট হোস্টের ৩৫% ও ৫৫% মান ঠিকমতো দেখা গেছে। সব মিলিয়ে ৩৭টি PASS।
- **সীমা** — ইনস্টল করা হয়নি বলে সরাসরি macOS HAL-এ লোড, Control Center-এর স্লাইডার, কিবোর্ড ইভেন্ট, প্রপার্টি নোটিফিকেশনের সিস্টেম সংযোগ, রিস্টার্টের পরে লেভেল এবং বাস্তব প্লেব্যাকের পরীক্ষা বাকি। প্যাকেজটি Developer ID-স্বাক্ষরিত বা নোটারাইজড নয়। macOS গ্রহণ করবে কি না পরীক্ষা করা হয়নি।

---

# HMH AudioSync 2.5 · চারটি আউটপুটে একই সিগন্যাল

১ জানুয়ারি ২০২৭। চলমান ২.৪-এ সিঙ্ক বন্ধ থাকা অবস্থায় সেভ করা কনফিগারেশন পড়া হয়েছে। চারটি আউটপুট নির্বাচিত ছিল। মাস্টার ও চারটি ডিভাইসের সফটওয়্যার গেইন ১০০%, মিউট বন্ধ। All apps বন্ধ থাকায় একটি অ্যাপের সেভ করা গন্তব্য কেবল দুই M4। অ্যাপটির গানের সেই মুহূর্তের অডিও নেওয়া হয়নি।

## একই উৎস, তিনটি অবস্থা

একটি পরীক্ষামূলক প্রসেস ১ kHz সিগন্যাল পাঠিয়েছে। অন্য ট্যাপের ইনপুট শূন্য ছিল। ব্যক্তিগত অডিও ব্যবহার হয়নি। আসল ডিভাইসগুলোর Core Audio কলব্যাক থেকে রেন্ডারারকে সময় ও ফ্রেমের সংখ্যা দেওয়া হয়েছে। স্পিকারের বাফারে শুধু শূন্য লেখা হয়েছে। টেবিলে আলাদা মেমরি বাফারে আউটপুটের পিক দেওয়া হলো।

| পরিস্থিতি | M4 silver | M4 cyan | VA2209-FHD | Mac mini Speakers |
|---|---:|---:|---:|---:|
| পুরোনো অ্যাপ রুট | 0.0079996 | 0.0079993 | 0 | 0 |
| ২.৫-এর গ্রুপ নির্বাচন | 0.0079994 | 0.0079985 | 0.0079663 | 0.0079961 |
| আবার পুরোনো রুট | 0.0079996 | 0.0079991 | 0 | 0 |

প্রতিটি অবস্থায় চার ডিভাইসের ফ্রেম বেড়েছে। ম্যাকের ডিফল্ট অপরিবর্তিত। আগের সমস্যার সঙ্গে মিলে যায় এমন একটি নির্দিষ্ট সফটওয়্যার কারণ পাওয়া গেছে। পরীক্ষাটি হার্ডওয়্যারের শব্দ, মনিটরের স্পিকার বা শব্দ পৌঁছানোর সময় যাচাই করে না।

## যাচাই

- আগের সেভ করা সেটিংসের কপি নিয়ে SwiftUI অফস্ক্রিন পরীক্ষায় চারটি ডিভাইসের টিক, All apps এবং সংরক্ষিত অ্যাপ রুট পাওয়া গেছে। চলমান অ্যাপ বা তার সেটিংস বদলানো হয়নি।
- পুরোনো রুট থেকে গ্রুপ নির্বাচন, পুনরায় নিজস্ব অ্যাপ রুট বাছলে সেটি মনে রাখা, নির্দিষ্ট খালি ও অফলাইন গন্তব্য সুরক্ষিত রাখা এবং আংশিক নীরবতার বার্তার পরীক্ষা পাস করেছে।
- একই প্রসেস তালিকায় রুট বদলাতে এখন বিদ্যমান ট্যাপের ম্যাট্রিক্স বদলায়। নতুন প্রসেস এলে আগের মতো ট্যাপ পুনর্গঠন হয়।
- সরাসরি শোনার সময় প্রথমে মাস্টার ভলিউম কমিয়ে নিন। চারটি আউটপুটের মিটার সক্রিয় থাকলেও কোনো স্পিকার নীরব থাকলে ওই ডিভাইসে আলাদাভাবে Test করে তার ভলিউম, সংযোগ ও অডিও প্লেব্যাক সুবিধা দেখুন।

---

# HMH AudioSync 2.4 · অনলাইন ও অফলাইন আউটপুট

১ জানুয়ারি ২০২৭। Mac-এর চলমান অডিও বা ডিফল্ট বদলানো হয়নি।

- **সরাসরি শনাক্তকরণ** — প্রথম স্ক্যানে HDMI, Mac mini Speakers, BlackHole 2ch ও HMH AudioSync পাওয়া গেছে। পরে M4 cyan, M4 silver এবং দুই M4-র Multi-Output Device-ও পাওয়া গেছে। বর্তমান অ্যাপের তালিকা দিয়ে ছয়টি নির্বাচনযোগ্য আউটপুট ও একটি তথ্যের সারি যাচাই হয়েছে। সেভ করা একটি অ্যাপ রুটের লক্ষ্য ছিল শুধু দুই M4। আগের বিল্ডের সাধারণ গ্রুপে HDMI নির্বাচিত থাকলেও ওই রুটে HDMI ছিল না।
- **আসল ডিভাইসে নীরব পরীক্ষা** — ডিফল্ট ও ব্যবহৃত আউটপুট বাদ দিয়ে Mac mini Speakers এবং BlackHole 2ch একসঙ্গে খুলে যথাক্রমে ১২৯,৫৩৬ ও ১৩১,০৭২ ফ্রেম পাওয়া গেছে। দ্বিতীয় পরীক্ষায় M4 silver, M4 cyan ও Mac mini Speakers একসঙ্গে ১৪৫,৪০৮, ১২০,৩২০ ও ১২৯,৫৩৬ ফ্রেম চালিয়েছে। সংখ্যাগুলো পৃথক স্ট্রিমে কাজ হওয়ার প্রমাণ। এগুলো থেকে স্পিকারে শোনা সময়ের ব্যবধান নির্ণয় করা যায় না।
- **ইন্টারফেস** — আসল ডিভাইস তালিকা, নমুনা নির্বাচন ও একটি কৃত্রিম অফলাইন USB নিয়ে ৪৪৮ × ৬৯০ পয়েন্টে অনলাইন সারি এবং বড় দৃশ্যে অফলাইন বিভাগ দেখা হয়েছে। পরীক্ষায় ব্যবহারকারীর নির্বাচন লেখা হয়নি।
- **স্বয়ংক্রিয় পরীক্ষা** — পাঁচটি একযোগে আউটপুটের মডেল, গ্রুপের সদস্যের পুনরাবৃত্তি ঠেকানো, শেষ টিক তুলে নীরব রাখা, ডিভাইসের নাম বদল, জ্যাক ও ভেতরের স্পিকার আলাদা পরিচয়ে রাখা এবং আগের অ্যাপ রুট পুনরুদ্ধার পাস হয়েছে। ৭,২০০ সেকেন্ডের সিমুলেটেড ড্রিফট পরীক্ষায় আপেক্ষিক রিড পজিশনের ত্রুটি ১ ms-এর নিচে।
- **সীমা** — ব্যবহৃত HDMI-তে পরীক্ষামূলক স্ট্রিম খোলা হয়নি। বাস্তবে দুই M4 ও HDMI একসঙ্গে শুনে সময় মেলানো, AirPlay এবং অন্য সব তৃতীয় পক্ষের ডিভাইস পরীক্ষা করা হয়নি। macOS যে আউটপুটগুলো Core Audio-তে প্রকাশ করে শুধু সেগুলো সরাসরি দেখা যায়। অফলাইনে শুধু পূর্বপরিচিত আউটপুট দেখানো হয়।

---

# HMH AudioSync 2.3 · Mac আউটপুট ও মেনু বার

৩১ ডিসেম্বর ২০২৬। এই Mac-এ আগে থেকে থাকা BlackHole 2ch দিয়ে HMH AudioSync নামে স্থায়ী পাবলিক আউটপুট তৈরি হয়েছে। নতুন ড্রাইভার ইনস্টল হয়নি। তৈরির আগে ও পরে ইনপুট, আউটপুট ও অ্যালার্টের ডিফল্ট একই ছিল। আলাদা প্রসেসের Core Audio তালিকায় ডিভাইসটি দৃশ্যমান ও ডিফল্ট আউটপুট হিসেবে নির্বাচনযোগ্য। macOS System Information-এ ৪৮ kHz, দুই ইনপুট ও দুই আউটপুট চ্যানেল পাওয়া গেছে। ডিভাইসটি স্পিকার তালিকা থেকে বাদ থাকে।

- **অডিও পরীক্ষা** — নতুন HMH AudioSync ডিভাইসে দুটি নিজস্ব টেস্ট প্রসেস আলাদা সিগন্যাল পাঠিয়েছে। ২৮,৬৭২ ফ্রেম, দুটি স্টেরিও ট্যাপ সঠিক ক্রমে, ফরম্যাট ত্রুটি ০। মেমরিতে মাপা পৃথক পিক ০.০০৮। ডিভাইস ৫০% ও অ্যাপ ২৫% হলে যথাক্রমে ০.০০৪ ও ০.০০২। EQ +৬ dB ও অন্য অ্যাপ মিউটে ০.০০৭৯৮ ও ০। রুট অদলবদলে পুরোনো চ্যানেল নীরব। ডিফল্ট অপরিবর্তিত।
- **মেনু বার** — নমুনা ডেটা ও কৃত্রিম অডিও ইঞ্জিনসহ AppKit স্ট্যাটাস আইটেমে ক্লিকের পরীক্ষা হয়েছে। ৪৪৮ × ৬৯০ পয়েন্ট ড্রপডাউনে Outputs, Apps, Mac, Sound, Live, বাংলা গাইড ও ক্যালিব্রেশন দেখা গেছে। আবার ক্লিক করলে ড্রপডাউন বন্ধ হয়েছে এবং পরীক্ষার ইঞ্জিন চালু থেকেছে।
- **স্বয়ংক্রিয় পরীক্ষা** — ২৯টি PASS। নতুন পরীক্ষায় সাধারণ ভলিউমে অ্যাপের মিটার, হেল্পার একত্র করা, নিজের আউটপুট বাদ দেওয়া, বিদ্যমান ডিভাইস, অনুপস্থিত বা বদলে যাওয়া ডিভাইস ও নির্বাচিত অবস্থা অন্তর্ভুক্ত।
- **সীমা** — Sound Settings থেকে সরাসরি ডিফল্ট বদলানো হয়নি। বাস্তব Chrome ও Spotify চালিয়ে হার্ডওয়্যারে শোনা, কলের সময় পরিবর্তন, Mac পুনরায় চালুর পর ডিভাইসের উপস্থিতি ও ডিভাইস মুছে ফেলা সরাসরি পরীক্ষা হয়নি। সিঙ্ক বন্ধের আগে আগের আউটপুট বাছুন।

---

# HMH AudioSync 2.2 · অডিও ক্যাপচার ও নিয়ন্ত্রণ

৩১ ডিসেম্বর ২০২৬। এই Mac-এ চলমান ২.১, আলাদা Core Audio পরীক্ষা এবং নতুন ২.২-এর সিমুলেশন আলাদাভাবে যাচাই করা হয়েছে।

## চলমান অ্যাপের পর্যবেক্ষণ

- শুরুতে ২.১ অ্যাপে Standby ছিল। তখন AudioSync-এর ইনপুট ও আউটপুট নিষ্ক্রিয় ছিল। পরের পর্যবেক্ষণে Sync active · Independent, ৪৮ kHz ক্যাপচার, Core Audio ইনপুট ও আউটপুট দুটিই সক্রিয় এবং তিনটি আউটপুট ডিভাইস যুক্ত পাওয়া গেছে।
- সেভ করা একটি অ্যাপের রুটে ছিল দুই Bluetooth স্পিকার। সক্রিয় গ্রুপের তিন ক্লায়েন্টের একটিতে প্লেব্যাক দেখা গেছে। সাধারণ গ্রুপে HDMI-ও নির্বাচিত থাকলেও শুধু দুই M4-এ সিগন্যাল সূচক দেখা গেছে। আলাদা রুটের হিসাবে এটিই প্রত্যাশিত। আগের অভিযোগের সব পরিস্থিতি পুনরুৎপাদন করা যায়নি।
- পুরোনো ও নতুন বিল্ড স্থানীয় ad hoc স্বাক্ষরযুক্ত। সিস্টেমে অডিও ক্যাপচারের অনুরোধের তথ্য ছিল। স্থায়ী অনুমতি বা নতুন বিল্ডে অনুমতি বহাল থাকার নিশ্চয়তা পাওয়া যায়নি। কোনো অনুমতি রিসেট করা হয়নি।

## সরাসরি Core Audio পরীক্ষা

আগে থেকেই থাকা, অব্যবহৃত এবং ডিফল্টের বাইরে থাকা BlackHole 2ch-এ দুটি পরীক্ষামূলক প্রসেস আলাদা চ্যানেলে ১ kHz সিগন্যাল পাঠিয়েছে। শুধু ওই দুই প্রসেসের ট্যাপ চালু হয়েছে। আউটপুট মেমরিতে মাপা হয়েছে। ব্যবহারকারীর অডিও রেকর্ড করা হয়নি।

| পর্যায় | পর্যবেক্ষণ |
|---|---|
| Core Audio | দুটি ৪৮ kHz স্টেরিও Float32 স্ট্রিম, প্রতি ফ্রেমে ৮ বাইট, দুটি সাবট্যাপ, ক্রম [0, 1]। উভয় ট্যাপে mutedWhenTapped সেটিং ফিরে এসেছে। ২৮,৬৭২ ফ্রেম, ফরম্যাট ত্রুটি ০। |
| পৃথক আউটপুট | প্রথমের বাঁ ও দ্বিতীয়ের ডান চ্যানেলে পিক প্রায় ০.০০৮। বাকি দুই চ্যানেলে ০। |
| ডিভাইস ৫০%, অ্যাপ ২৫% | প্রথমের পিক ০.০০৪, দ্বিতীয়ের ০.০০২। |
| প্রথমে EQ +৬ dB, দ্বিতীয় মিউট | প্রথমে প্রায় ০.০০৭৯৮, দ্বিতীয়তে ০। |
| রুট অদলবদল ও মিউট খোলা | সিগন্যাল দুটো বিপরীত গন্তব্যে পাওয়া গেছে। পুরোনো চ্যানেল দুটো শূন্য। পরীক্ষার আগে ও পরে macOS ডিফল্ট একই ছিল। |

পরীক্ষাটিতে মূল C++ রেন্ডারার ব্যবহার করা হয়েছে। স্বতন্ত্র টেস্ট প্রোগ্রামের অনুমতি এবং অ্যাপের অনুমতি পৃথক হতে পারে। ট্যাপ সেটিং পড়ে আসল স্পিকারে মূল শব্দ পুরোপুরি বন্ধ থাকার প্রমাণ পাওয়া যায় না।

## ২.২ পরিবর্তন ও রিগ্রেশন

- আগে Bypass থাকলে EQ, Boost বা Balance বদলেও প্রসেসিং বন্ধ থাকত। এখন সম্পাদনায় ওই সেটিং সক্রিয় হয়। ইচ্ছাকৃত Bypass, সব আউটপুটের Bypass ও ডিভাইসের নিজস্ব সেটিং বজায় থাকে। Re-Sync একই ক্যাপচার রেখে শুধু আউটপুট খোলার বদলে নতুন ক্যাপচার চালুর চেষ্টাও করে। একাধিক ট্যাপের ক্রম ও সাবট্যাপের সংখ্যা প্রস্তুত হওয়ার জন্য অপেক্ষা যোগ হয়েছে।
- নিয়ন্ত্রিত সিগন্যাল ও কৃত্রিম ডিভাইসে ইনপুট, মিক্স, আউটপুট, মিউটের প্রতিক্রিয়া, ভুল চ্যানেল সংখ্যা, ফ্রেম থামা, পুনঃসংযোগ, সেভ করা রুট, EQ, ক্যালিব্রেশন এবং Sleep/Wake পরীক্ষায় উত্তীর্ণ। ৭,২০০ সেকেন্ডের সিমুলেশনে ৪৪.১ ও ৪৮ kHz ক্লকের আপেক্ষিক রিড পজিশনের ত্রুটি ১ ms-এর নিচে। বাস্তব ঘরে শোনা শব্দের ব্যবধান এর থেকে জানা যায় না।
- ৪০০ পয়েন্ট চওড়া অফস্ক্রিন SwiftUI উইন্ডোতে আটটি বাংলা ধাপ, প্রথম স্ক্রিন থেকে মিক্সারে যাওয়া ও Live ট্যাবের দৃশ্য নমুনা ডেটায় পরীক্ষা করা হয়েছে।
- চলমান ২.১ বন্ধ করা হয়নি। ২.২-এর সম্পূর্ণ সিস্টেম ক্যাপচার, আসল Chrome ও Spotify-র একসঙ্গে প্লেব্যাক, বাস্তব HDMI ও Bluetooth-এ শব্দ, ডুপ্লিকেট শোনা যায় কি না এবং সরাসরি Re-Sync যাচাই বাকি। প্লেয়ার থামিয়ে পুরোনো অ্যাপ Quit করে ২.২ খুলুন। Start Sync-এর পর সাধারণ অডিও ফাইল দিয়ে Live মিটার দেখুন। Master মিউটে শুধু Output নীরব হওয়ার কথা। মিউট খুলে ডিভাইস ও অ্যাপের মিউট একবারে একটি করে পরীক্ষা করুন।

---

# HMH AudioSync 2.1 · অ্যাপের আলাদা আউটপুট

৩১ ডিসেম্বর ২০২৬। নিচে সিমুলেশন ও সরাসরি পর্যবেক্ষণ আলাদা রাখা হয়েছে।

| পরীক্ষা | ফলাফল |
|---|---|
| SwiftUI অফস্ক্রিন | ৪০০ পয়েন্ট প্রস্থে Chrome-এর HDMI, Spotify-এর একাধিক গন্তব্য ও অফলাইন লেবেল, বন্ধ Zoom এবং ডিফল্ট গ্রুপের বাইরে থাকা আউটপুট দেখা গেছে। নমুনা ডেটা ব্যবহার করা হয়েছে। |
| Swift রাউটিং | একই অ্যাপের হেল্পার শনাক্তকরণ, আলাদা রুটে ১০০% গেইন, ডিফল্ট গ্রুপ, খালি নির্বাচন, JSON সংরক্ষণ, আইডি বদলে ফিরে আসা ও নতুন প্রসেস শনাক্তের আগে নীরবতা পাস করেছে। |
| তিনটি আলাদা সিগন্যাল | একসঙ্গে HDMI-তে Chrome ও Spotify, দুই স্পিকারে শুধু Spotify এবং হেডফোনে শুধু Zoom-এর নমুনা পাওয়া গেছে। অনির্বাচিত চ্যানেল ও অবশিষ্ট অডিও মেশেনি। |
| চলমান অবস্থায় পরিবর্তন | Chrome হেডফোনে সরালে পুরোনো কিউ বাদ গেছে। দুই স্পিকারে Spotify চলেছে। এরপর Spotify মিউট, সব রুট স্থগিত, বাফারের আকার বদল ও সাধারণ আউটপুটে ফেরা পাস করেছে। AddressSanitizer ও UndefinedBehaviorSanitizer ত্রুটি দেয়নি। |
| কন্ট্রোলারের মডেল | HDMI বিচ্ছিন্ন হলে অ্যাপটির অন্য আউটপুটে যাওয়ার পথ ছিল না। সব গন্তব্য অফলাইন থাকা অবস্থায় Sleep/Wake, পুনঃসংযোগ ও অ্যাপ পুনরায় চালু হওয়ার টেস্ট পাস। |
| সময় | আলাদা রিংয়ে একই রাউটেড সিগন্যাল দিয়ে ৭,২০০ সেকেন্ড সিমুলেশনে ৪৪.১ ও ৪৮ kHz-এর আপেক্ষিক রিড পজিশনের ত্রুটি ১ ms-এর নিচে। EQ, অ্যাপ মিক্স ও Virtual 3D-সহ ১০৪ ms সংশোধনের টেস্টে মডেল করা পার্থক্য ০.০৫ ms-এর নিচে। |

**বাস্তব সীমা** — Chrome, Spotify ও Zoom সরাসরি চালিয়ে অডিও ট্যাপ বা ডিভাইসগুলোর শব্দ যাচাই করা হয়নি। বাস্তব আনপ্লাগ, পাওয়ার স্টেট, হেডফোনের অনুভূতি, ঘরের শব্দের ব্যবধান ও টানা দুই ঘণ্টার হার্ডওয়্যার প্লেব্যাক যাচাই বাকি। কোনো ভার্চুয়াল ড্রাইভার বা macOS Sound পরিবর্তন করা হয়নি।

---

# HMH AudioSync 2.0 · ৩১ ডিসেম্বর ২০২৬

- **সরাসরি পর্যবেক্ষণ** — অডিও চালু না করে Core Audio তালিকা থেকে একটি সক্রিয় অ্যাপে তিনটি প্রসেস ও VA2209-FHD HDMI ৪৮ kHz দেখা গেছে। অফস্ক্রিন SwiftUI-তে নমুনা ডেটাসহ ৪০০ পয়েন্ট প্রস্থে Outputs, Apps ও Sound দেখা হয়েছে।
- **Apps** — Chrome, হেল্পার ও Spotify-এর নমুনা দিয়ে আলাদা মিউট, গেইন, অ্যাপ বন্ধ হওয়া, পুনরায় যোগ, অবশিষ্ট অডিও একবার মেশানো ও অপেক্ষমাণ ইনপুট পরীক্ষা হয়েছে।
- **Signal processing** — ৪৪.১ ও ৪৮ kHz-এ ১০টি EQ কেন্দ্র +৬ dB, Bass shelf, +১২ dB Boost, ০.৯৮ পিক, Night-এ ০.৩২, ব্যালান্স, Bypass ও সরাসরি সিগন্যালের শুরু পরীক্ষা পাস করেছে। Virtual 3D ০/৫০/১০০%-এ দ্বিতীয় আউটপুট অপরিবর্তিত ছিল। বিপরীত চ্যানেল ১৬ ও ১৭ ফ্রেম পরে এসেছে।
- **সমন্বিত সিমুলেশন** — দুই অ্যাপ, Voice ও Music প্রোফাইল, হেডফোন ইফেক্ট ও ১০৪ ms সংশোধনসহ ৪৮ kHz HDMI এবং ৪৪.১ kHz Bluetooth-এ মডেল করা ১৯ ও ১২৩ ms ডিলে যোগ করে ব্যবধান ০.০৫ ms-এর নিচে। ৭,২০০ সেকেন্ডের আলাদা ড্রিফট সিমুলেশনে আপেক্ষিক কার্সর ত্রুটি ১ ms-এর নিচে। DSP টেস্টে AddressSanitizer ও UndefinedBehaviorSanitizer ত্রুটি দেয়নি।
- **সীমা** — বাস্তব মাল্টি-ট্যাপ, Chrome ও Spotify একসঙ্গে শোনা, আউটপুট বিচ্ছিন্ন করা, Mac স্লিপ, হেডফোনে স্থানিক অনুভূতি ও ঘরে শব্দ পৌঁছানোর সময় অযাচাইকৃত। পুরোনো অ্যাপ ও Mac-এর অডিও চলতে দেওয়া হয়েছে।

---

# HMH AudioSync 1.1 · একাধিক ধরনের আউটপুট

৩১ ডিসেম্বর ২০২৬। চলমান অ্যাপ, সিস্টেম অডিও, ব্যবহারকারীর সেটিংস ও Mac-এর পাওয়ার স্টেট অপরিবর্তিত রেখে পরীক্ষা করা হয়েছে।

| পরীক্ষা | ফলাফল |
|---|---|
| সরাসরি Core Audio তালিকা ও ফরম্যাট পরীক্ষা | VA2209-FHD একমাত্র নির্বাচনের উপযোগী আউটপুট। HDMI, ৪৮ kHz, দুই চ্যানেল, Float32 PCM, চ্যানেল ১ ও ২, রিপোর্ট করা সময় ১৯ ms। |
| আউটপুট ফিল্টার | Mac mini Speakers, BlackHole 2ch ও ইনপুট-ওনলি BY-V20 বাদ গেছে। BY-V20 মাইক হিসেবে শনাক্ত হয়েছে। |
| সিমুলেটেড ডিভাইস ও আসল Controller | HDMI, DisplayPort, USB, Bluetooth, হেডফোন ও লাইন আউট এককভাবে নির্বাচন, মিশ্র গ্রুপের ভলিউম, মিউট, ডিলে, Reset এবং পুরোনো Bluetooth সেটিংস লোড পাস করেছে। |
| সিমুলেটেড রুট পরিবর্তন | একই UID-তে ইন্টারনাল স্পিকার প্রত্যাখ্যান, পুনঃসংযোগের সময় জ্যাক খোলা, শেষ জ্যাক বিচ্ছিন্ন হলে অপেক্ষা, সেভ করা আউটপুট পুনরায় যোগ, Sleep/Wake ও Stop পাস করেছে। |
| C++ রেন্ডার | পছন্দের স্টেরিও চ্যানেল, অব্যবহৃত চ্যানেল নীরব রাখা, পাশের মনো ও স্টেরিও ডিভাইস এবং রুট বাতিলে নীরব আউটপুট পাস করেছে। |
| স্বয়ংক্রিয় পরীক্ষা | `make check` ও `.build/rendertests --long` পাস। ৭,২০০ সেকেন্ড সিমুলেশনে আপেক্ষিক রিড পজিশনের ত্রুটি ১ ms-এর নিচে, কোনো হার্ড রিসেট নেই। |

**বাস্তব পরীক্ষার সীমা** — এই সংস্করণে অ্যাপ খুলে UI বা লাইভ প্লেব্যাক পরীক্ষা করা হয়নি। HDMI-তে শব্দ শোনা, USB/জ্যাক/Bluetooth মিশ্র প্লেব্যাক, জ্যাকের বাস্তব পোর্ট নোটিফিকেশন এবং সাউন্ড লিক, প্রকৃত Sleep/Wake, রুম ক্যালিব্রেশন ও দীর্ঘমেয়াদি প্লেব্যাক এখনো যাচাই বাকি। নিচের ১.০ রিপোর্টটি আগের সংস্করণের ইতিহাস।

---

# HMH AudioSync 1.0 · পরীক্ষার রিপোর্ট

২৬ ডিসেম্বর ২০২৬, Mac mini M4, macOS 27.3.1, arm64। পরীক্ষা করা অ্যাপ `dist/HMH AudioSync.app`।

## Mac-এ যা যাচাই হয়েছে

| পরীক্ষা | পর্যবেক্ষণ |
|---|---|
| ডিভাইস শনাক্তকরণ | দুই M4-কে আলাদা আউটপুট হিসেবে এবং HS-05-কে তৃতীয় আউটপুট হিসেবে পাওয়া গেছে। প্রত্যেকটিতে ২ চ্যানেল, ৪৪.১ kHz। |
| অডিও ইনপুট | BY-V20 USB মাইক ৪৮ kHz-এ শনাক্ত হয়েছে। ক্যালিব্রেশন উইন্ডোতে মাইকটি নির্বাচিত দেখিয়েছে। |
| ডিলে | Core Audio-এর হিসাবে M4 দুটির প্রায় ১২৩ ms ও HS-05-এর ৯৪ ms। প্রাথমিক সংশোধন যথাক্রমে ০, ০ ও ২৯ ms। এগুলো ঘরের মাপ নয়। |
| একসঙ্গে আউটপুট | Private Aggregate Device-এ সঠিক ক্রমে ছয়টি চ্যানেল। নীরব পরীক্ষায় ১১৯,২৯৬ ও টোন পরীক্ষায় ২৫২,৪১৬ ফ্রেম। ডিফল্ট আউটপুট একই ছিল। |
| আলাদা আউটপুট | স্বাধীন স্ট্রিমের পরীক্ষায় তিনটি আউটপুটে যথাক্রমে ১৪৫,৯২০, ১২৬,৯৭৬ ও ১১৯,২৯৬ ফ্রেম। একেকটি স্ট্রিম খোলার সময় আলাদা বলে সংখ্যা আলাদা। |
| লাইভ সিস্টেম অডিও | চূড়ান্ত অ্যাপে ৪৮ kHz সিস্টেম অডিও ট্যাপ এবং তিনটি আউটপুট চালু হয়েছে। আলাদা afplay প্রসেস থেকে ১২ সেকেন্ডের টেস্ট ফাইল চালানোর সময় তিনটি আউটপুটের বাফারেই শূন্যের বেশি সিগন্যাল দেখা গেছে। অডিও থামার পর তিনটি সূচকই বন্ধ হয়েছে। |
| নিয়ন্ত্রণ | Select all, ১০ ms ম্যানুয়াল পরিবর্তন ও Reset, মাস্টার এবং দ্বিতীয় M4-এর মিউট/আনমিউট, Re-Sync, Stop Sync ও ক্যালিব্রেশন বাতিল পরীক্ষা হয়েছে। |
| গ্রুপ বদল | চলমান সেশনে HS-05 আনচেক করলে দুই M4-এর গ্রুপ এবং আবার চেক করলে তিনটির গ্রুপ চালু হয়েছে। |
| সেটিং সংরক্ষণ | অ্যাপ বন্ধ করে আবার খোলার পর তিনটি নির্বাচিত ডিভাইস ও ৪৫% মাস্টার পাওয়া গেছে। |
| প্যাকেজ | স্থানীয় ad-hoc সিগনেচার যাচাই হয়েছে। Developer ID বা Apple notarization নেই। |

## কৃত্রিম সিগন্যাল দিয়ে যা যাচাই হয়েছে

- বাইরের কোনো সাউন্ড ফাইল ছাড়াই স্টেরিও চ্যানেল, ভলিউমের অনুপাত, মিউট, আলাদা ডিলে ও টেস্ট টোন রাউটিংয়ের পরীক্ষা পাস করেছে।
- ৪৪.১ ও ৪৮ kHz-এ প্রতিফলন এবং নয়েজসহ ২১৩ ms ডিলে থেকে যথাক্রমে ২১২.৭৯ ও ২১২.৭৯ ms পাওয়া গেছে। নীরবতা, শুধু নয়েজ এবং ৩০ ms অমিল প্রত্যাখ্যান করেছে।
- বিপরীত দিকে ১০০ ppm করে ড্রিফটের সিমুলেশনে ৭,২০০ সেকেন্ডের অডিও প্রসেস করা হয়েছে। সফটওয়্যারের দুই রিড পজিশনের আপেক্ষিক ত্রুটি ১ ms-এর নিচে ছিল। কোনো হার্ড রিসেট হয়নি। এটি বাস্তব স্পিকারের শব্দের সময় নির্দেশ করে না।
- AddressSanitizer ও UndefinedBehaviorSanitizer সক্রিয় করে ছোট রেন্ডার টেস্টে ত্রুটি পাওয়া যায়নি।

## বাস্তব ঘরে যে পরীক্ষাগুলো বাকি

অডিও বাফারে সিগন্যাল পাঠানোর পর স্পিকার থেকে শব্দ বের হওয়া ও শোনার জায়গায় পৌঁছানো দুটি আলাদা ঘটনা। নিচের ধাপগুলো শেষ না হওয়া পর্যন্ত বাস্তব সিঙ্কের নির্ভুলতা নিশ্চিত নয়।

1. তিনটি রুমে সঠিক স্পিকার থেকে Test টোন শোনা যাচ্ছে কি না শুনে নিশ্চিত করুন। একই BY-V20 মাইক দিয়ে Auto Calibrate এবং Apply delays শেষ করুন।
2. Verify timing দিয়ে তিন রুমের ব্যবধান মাপুন। প্রথম লক্ষ্য ১০ ms বা কম। ৩০ মিনিট পর আবার যাচাইয়ের জন্য আগের সেটিং রেখে তিন রুমের কাঁচা মাপ নিন। প্রতিটি কাঁচা মাপের সঙ্গে আগে প্রয়োগ করা ডিলে যোগ করে সর্বোচ্চ ও সর্বনিম্ন সময়ের ব্যবধান দেখুন। লক্ষ্য ২০ ms বা কম। নতুন মাপ সেভ না চাইলে Cancel করুন।
3. বাস্তব Bluetooth-এ টানা দুই ঘণ্টার প্লেব্যাক, ড্রপআউট, পপ বা ক্লিক, স্পিকারের পাওয়ার বন্ধ করে পুনঃসংযোগ, Sleep/Wake এবং অনুমতি প্রত্যাখ্যানের পূর্ণ পরীক্ষা হয়নি। দুর্বল সিগন্যাল বা ডিভাইসের অভ্যন্তরীণ বাফার বদলালে আবার মাপুন।

শেষ পর্যবেক্ষণে অ্যাপ Standby-তে আছে। সিস্টেম অডিও সিঙ্ক বন্ধ এবং তিনটি স্পিকার সেভ করা।
