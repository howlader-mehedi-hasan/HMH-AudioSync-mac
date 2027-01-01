# HMH AudioSync · GitHub Releases

[সর্বশেষ ডাউনলোড](https://github.com/howlader-mehedi-hasan/HMH-AudioSync-mac/releases/latest) · [পুরোনো সব সংস্করণ](https://github.com/howlader-mehedi-hasan/HMH-AudioSync-mac/releases)

**[v2.9.2](https://github.com/howlader-mehedi-hasan/HMH-AudioSync-mac/releases/tag/v2.9.2) · Mac 2.9.2 + Android 1.1.1 + ঐচ্ছিক ড্রাইভার 1.0**

Mac → Open at Login চালু ও অনুমোদিত থাকলে পরেরবার অ্যাপ চালু হলে সেভ করা আউটপুটে সিঙ্ক শুরু হবে। টিক বন্ধ থাকলে Start Sync চাপুন। আগের Android অ্যাপ ও ড্রাইভার পুনরায় ইনস্টল করতে হবে না। [পরীক্ষার রিপোর্ট](TEST-REPORT.md)

আগের Mac 2.9 + Android 1.1.1 প্যাকেজের ট্যাগ [v2.9.1](https://github.com/howlader-mehedi-hasan/HMH-AudioSync-mac/releases/tag/v2.9.1)। আগের `v2.9-android-1.1.1` সোর্স ট্যাগটিও একই কমিটে আছে। মূল `v2.9` ট্যাগে Android 1.1.0 আছে। ফোনে শব্দ না এলে 1.1.1 দিয়ে আপডেট করুন। [পরীক্ষার ফল](Android/PLAYBACK-FIX-BN.md)

## আগের সোর্স কীভাবে রাখা হয়েছে

প্রথম কমিটে Mac 1.0 ছিল। সেই কমিট থেকে 1.0 অ্যাপটি নতুন করে বিল্ড করা হয়েছে। 2.0 থেকে 2.9 ও ফোনের পরের প্যাচের কমিটগুলো সংরক্ষিত সোর্স ZIP থেকে তৈরি। প্রতিটি কমিটের বিবরণে আর্কাইভের SHA-256 আছে। কমিটের তারিখটি সোর্স সংরক্ষণের তারিখ। পুরোনো বিল্ডের আসল প্রকাশের তারিখ হিসেবে সেটি ব্যবহার করবেন না।

## নতুন সংস্করণ প্রকাশের ধাপ

১. Mac-এর জন্য `Resources/Info.plist`-এ CFBundleShortVersionString ও CFBundleVersion, Android-এর জন্য `Android/AndroidManifest.xml`-এ versionName ও versionCode প্রয়োজন অনুযায়ী বাড়ান। Android-এর আগের সাইনিং কী নিরাপদ ব্যাকআপ থেকে ব্যবহার করুন। [Android বিল্ড](Android/README.md) ও [ড্রাইভার বিল্ড](Driver/README.md) দেখুন।

২. প্রযোজ্য পরীক্ষাগুলো চালান। `make check`, `make phonecheck discoverycheck`, `make nativecheck` দিয়ে শুরু করুন। নতুন খালি ফোল্ডারে Mac অ্যাপ বিল্ড করুন। Android বদলালে `Android/build.sh` দিয়ে APK তৈরি করুন। `Tools/package-release.sh` চালানোর আগে গন্তব্য দেখুন। Mac-এর সংস্করণ অপরিবর্তিত থাকলে আগের প্যাকেজ ওভাররাইট না করে আলাদা ফোল্ডার ব্যবহার করুন।

৩. সোর্স এবং ডকুমেন্টেশন পর্যালোচনা করে কমিট করুন। `git diff --cached --check` ও `git diff --cached --stat` দেখুন। `dist/`, `.build/`, `Android/.signing/`, `Android/build/`, `Android/releases/`, ব্যক্তিগত সেটিংস ও গোপন কী কখনো কমিট বা আপলোড করবেন না। README-এর লিংক আপডেট করুন।

৪. সংস্করণের কমিটে নতুন annotated tag দিন। যেমন পরের Mac রিলিজ 3.0 হলে `git tag -a v3.0 -m "HMH AudioSync 3.0"`। প্রথমে `git push --dry-run origin main --follow-tags` যাচাই করুন। তারপরে `git push origin main --follow-tags` দিন।

৫. GitHub-এ **Releases → Draft a new release** থেকে ওই ট্যাগ বাছুন। Mac ZIP, ফোনের APK, ড্রাইভার PKG, সোর্স ZIP, বাংলা গাইড, রিপোর্ট এবং সব ফাইলের নতুন SHA256SUMS যুক্ত করুন। পরিবর্তন, প্রয়োজনীয় সিস্টেম, সিগনেচার ও সীমাবদ্ধতার কথা লিখুন। পুরোনো রিলিজ অপরিবর্তিত রাখুন।

৬. প্রকাশের আগে চেকসম মিলিয়ে নিন। সর্বশেষ সংস্করণকে **Latest** হিসেবে প্রকাশ করে ডাউনলোড লিংকগুলো পরীক্ষা করুন।
