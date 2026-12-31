## Android 1.1.1

Mac 2.9 রেখে এই প্যাচটি Android/releases/v1.1.1 থেকে প্রকাশ করতে পারবেন। ট্যাগ android-v1.1.1। APK, সোর্স ZIP, PLAYBACK-FIX-BN.md ও SHA256SUMS এই ফোল্ডারেই আছে। আগের Mac রিলিজ অক্ষত রাখুন।

## আগের যৌথ সংস্করণ

# সংস্করণভিত্তিক লোকাল বিল্ড ও GitHub Releases

বর্তমান জোড়া **Mac 2.9** ও **Android 1.1.0**। মূল সোর্স একটিই Git প্রজেক্টে। Mac অ্যাপে পরিবর্তন হলে Resources/Info.plist-এ CFBundleShortVersionString ও CFBundleVersion বাড়ান। Android আপডেটে Android/AndroidManifest.xml-এর versionName এবং versionCode দুটোই বাড়ান। ইতিমধ্যে বিতরণ করা সংস্করণের ফাইল বদলাবেন না।

## ১ · নিজের Mac-এ তৈরি এবং যাচাই

প্রজেক্টের মূল ফোল্ডারে চালান। Android-এর প্রয়োজনীয় টুল ও গোপন signing backup-এর নির্দেশনা Android/README.md-এ আছে। নতুন মেশিনে আগের signing backup ফেরত আনতে ভুলবেন না।

```sh
make check
make phonecheck discoverycheck
make app BIN="dist/v2.9/HMH AudioSync.app"
Android/build.sh
Tools/package-release.sh
(cd dist/v2.9 && shasum -a 256 -c SHA256SUMS)
```

নতুন সংস্করণ হলে উদাহরণের নম্বর বদলান। প্যাকেজ স্ক্রিপ্টটি দুই সংস্করণ পড়ে ফাইল মেলায়। Mac-এর GitHub অ্যাসেট হবে Mac ZIP। ফোনের জন্য APK। গাইড, রিপোর্ট, চেকসম এবং সোর্স ZIP-ও পাবেন। ড্রাইভার আগের সংস্করণের মতোই আছে। আগে থেকে ইনস্টল থাকলে আবার দেওয়ার দরকার নেই।

## ২ · সোর্স সংরক্ষণ

প্রথমে পরিবর্তনগুলো পর্যালোচনা করুন। Android/.signing, Android/build, Android/releases, dist ও .build সোর্স কমিটে যাবে না। কোনো গোপন তথ্য, ব্যক্তিগত স্ক্রিনশট বা কী যোগ করবেন না।

```sh
git status --short
git add -- .gitignore Android Sources Tests Tools Resources Driver Makefile README.md ROADMAP-BN.md TEST-REPORT.md RELEASES-BN.md
git diff --cached --check
git diff --cached --stat
git diff --cached --name-only
```

পর্যালোচনার পরে একই অবস্থার কোড একবার কমিট করে ট্যাগ দিন। পরবর্তী পরিবর্তনগুলো ছোট ছোট কমিট করে শেষে নতুন ট্যাগ দিন। Android আলাদা আপডেট হলে android-v1.1.1-এর মতো আলাদা ট্যাগ ব্যবহার করা যায়।

```sh
git commit -m "HMH AudioSync 2.9 and HMH Audio Receive 1.1.0"
git tag -a v2.9 -m "Mac 2.9 + Android 1.1.0"
git remote get-url origin
```

## ৩ · আপনি প্রকাশ করতে চাইলে

রিমোট ও রিপোজিটরির দৃশ্যমানতা যাচাইয়ের পরে এই কমান্ড দুটি সোর্স ও ট্যাগ GitHub-এ পাঠাবে। এগুলো লোকাল বিল্ড বা স্ক্রিপ্টের অংশ নয়।

```sh
git push origin main
git push origin v2.9
```

GitHub-এ রিপোজিটরির Releases খুলে নতুন Draft বানান। বিদ্যমান v2.9 ট্যাগ বাছুন। dist/v2.9 থেকে HMH-AudioSync-Mac.zip, HMH-Audio-Receive-1.1.0.apk, HMH-AudioSync-Source.zip, Guide-BN.html, TEST-REPORT.md, SHA256SUMS দিন। Android-এর আলাদা সোর্স ZIP-ও যুক্ত করতে পারেন। SHA256SUMS-এর সঙ্গে সব ফাইল মিলিয়ে নিন। GitHub-এর নিজের তৈরি source archive-এ ট্যাগের সোর্স থাকবে। লোকাল Mac ও Android বিল্ড আলাদাভাবে আপলোড করতে হবে।

বাস্তব ফোন ও Wi-Fi-তে যাচাই শেষ না হলে পরীক্ষামূলক প্রকাশ হিসেবে চিহ্নিত রাখুন। Apple Developer ID ও notarization নেই। Android APK স্থানীয় চাবি দিয়ে স্বাক্ষরিত। যাচাই করে তবেই Publish করুন। পরের সংস্করণের জন্য পুরোনো ট্যাগ বা অ্যাসেট বদলাবেন না।
