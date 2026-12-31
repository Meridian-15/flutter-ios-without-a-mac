# How do I build and test a Flutter iOS app without a Mac?

Use GitHub Actions macOS runners to test your Flutter app, boot an iPhone simulator, capture a screenshot, and build a signed IPA for TestFlight from Windows or Linux. Standard macOS runners are free in public repositories. Every push tests the app, grabs a simulator screenshot, and compiles an unsigned Release `Runner.app` with no Apple account. Once you add Apple signing secrets, the same workflow archives with Xcode 27 and uploads to TestFlight.

<img src="docs/simulator.png" width="230" alt="This template's Flutter app in the iPhone simulator, captured by GitHub Actions">

That's this repository's app on December 29, 2026, from [its first green run](https://github.com/Meridian-15/flutter-ios-without-a-mac/actions/runs/52634703091).

We're [Roomier](https://roomier.dev/mac/flutter-ios-without-a-mac), and we rent out Macs. If you need to tap through your app instead of reading CI screenshots, `npx -y roomier up` in your project folder on Windows or Linux builds it on a rented Mac mini M6 and opens it in an iPhone simulator in your browser. It's US$139 a month, US$59 a week, or [US$15 a day](https://roomier.dev/mac/order?for=day&from=github). A day or week ends on its own, and you can cancel a month any day and [only pay for the days you had it](https://roomier.dev/mac/order?for=month&from=github).

## Add this to an existing Flutter app (Windows or Linux)

1. **Commit your `ios/` folder.** If your project was created without iOS, generate it on Windows or Linux first:

```sh
flutter create --platforms=ios .
```

2. **Copy `.github/workflows/ios.yml` and `ci/`** from this repository into yours, then stage the scripts as executable (works on Windows Git Bash, PowerShell, Linux, and macOS):

```sh
git add --chmod=+x ci/*.sh
```

3. **Match your Flutter version.** Set `FLUTTER_VERSION` in `.github/workflows/ios.yml` to match `flutter --version` on your machine.
4. **Push to `main`.** Open the **Actions** tab. In a few minutes, download `ios-simulator-screenshot` (`simulator.png`) and `ios-unsigned-app` (`Runner-unsigned.app.zip`). No Apple account needed.

Starting from scratch instead? Click **Use this template**, push to `main`, and download the two artifacts from **Actions**. Before signing for TestFlight, replace `PRODUCT_BUNDLE_IDENTIFIER` in `ios/Runner.xcodeproj/project.pbxproj` with your own reverse-domain ID.

## Signing and TestFlight secrets (no Mac required)

Run these commands in Git Bash or WSL on Windows (or any Linux/macOS terminal). You need membership in the [Apple Developer Program](https://developer.apple.com/programs/) (US$99/year). The `gh secret set` lines use the [GitHub CLI](https://cli.github.com/); if you don't use `gh`, paste each value in **Settings -> Secrets and variables -> Actions**.

Until the secrets exist, a manual run or `v*` tag fails in a few seconds on Linux and lists each missing secret in plain English.

### 1. Distribution certificate (`CERTIFICATE_P12`, `CERTIFICATE_PASSWORD`)

Create a private key and Certificate Signing Request (`MSYS_NO_PATHCONV=1` keeps Git Bash on Windows from rewriting the `-subj` path):

```sh
MSYS_NO_PATHCONV=1 openssl req -new -newkey rsa:2048 -nodes \
  -keyout app.key -out app.csr \
  -subj "/emailAddress=you@example.com/CN=Your Name/C=US"
```

Upload `app.csr` at [Apple Certificates](https://developer.apple.com/account/resources/certificates/add), pick **Apple Distribution**, and download `distribution.cer`. Export a `.p12` and save both secrets:

```sh
openssl x509 -inform der -in distribution.cer -out distribution.pem
openssl pkcs12 -export -legacy -inkey app.key -in distribution.pem -out certificate.p12
base64 < certificate.p12 | gh secret set CERTIFICATE_P12
gh secret set CERTIFICATE_PASSWORD
```

Keep `-legacy` on OpenSSL 3 so macOS can import the `.p12` (drop `-legacy` if `openssl version` is 1.1). Never commit `app.key`; Apple does not keep a copy.

### 2. Provisioning profile (`PROVISIONING_PROFILE`)

Register your exact `PRODUCT_BUNDLE_IDENTIFIER` under [Identifiers](https://developer.apple.com/account/resources/identifiers/add/bundleId), then create an **App Store Connect** profile under [Profiles](https://developer.apple.com/account/resources/profiles/add) using that Bundle ID and distribution certificate. Download `profile.mobileprovision` and save it:

```sh
base64 < profile.mobileprovision | gh secret set PROVISIONING_PROFILE
```

### 3. App Store Connect API key (`APP_STORE_KEY`, `APP_STORE_KEY_ID`, `APP_STORE_ISSUER_ID`)

Create the app record in [App Store Connect](https://appstoreconnect.apple.com/apps), then create a key under **Users and Access ->** [Integrations -> App Store Connect API](https://appstoreconnect.apple.com/access/integrations/api) with the **App Manager** role. Download the `.p8` file (Apple lets you download it once) and save the three secrets (pass the raw `.p8` text, not base64):

```sh
gh secret set APP_STORE_KEY < AuthKey_XXXXXXXXXX.p8
gh secret set APP_STORE_KEY_ID
gh secret set APP_STORE_ISSUER_ID
```

Open **Actions -> iOS -> Run workflow**, check **Upload signed IPA to TestFlight**, and run it (or push a tag like `v1.0.0`).

## What this template doesn't handle

- **Flavors and custom schemes:** Assumes the default `Runner` scheme and `Release` configuration. Flavored apps need `--flavor` and per-flavor scheme/configuration wiring.
- **App extensions** (widgets, notification service extensions, share extensions, watch apps): Signing takes one `PROVISIONING_PROFILE` for the main `Runner` target. Each extension needs its own Bundle ID and provisioning profile.
- **Gitignored files (Firebase `GoogleService-Info.plist`, `.env`):** Not present in CI unless committed or decoded from a GitHub secret before building. The scripts stop early if `project.pbxproj` references a missing `GoogleService-Info.plist`.
- **Code generation (`build_runner`):** Runs `flutter pub get`, not `dart run build_runner build`. Add your generation step before `ci/test.sh` if your app needs it.
- **Existing TestFlight build numbers higher than `GITHUB_RUN_NUMBER`:** `ci/archive.sh` passes `--build-number="${CI_BUILD_NUMBER:-${GITHUB_RUN_NUMBER:-1}}"`. Set `CI_BUILD_NUMBER` if App Store Connect already has a higher build number for your version.
- **Older iOS targets and legacy CocoaPods:** Flutter 3.50 supports iOS 15 to 27 (iOS 14 and earlier are unsupported). CocoaPods works if your `ios/Podfile` is committed and builds on Xcode 26/27, though CocoaPods Trunk became read-only in December 2026.

## What runs on GitHub's Macs and what it costs

| Job | When it runs | Runner | Needs Apple account? | Output |
| --- | --- | --- | --- | --- |
| `simulator` | Every push and PR | `macos-26` or `macos-26-intel` | No | `ios-simulator-screenshot` (`simulator.png`) |
| `unsigned` | Every push and PR | `macos-26` or `macos-26-intel` | No | `ios-unsigned-app` (`Runner-unsigned.app.zip`) |
| `secrets` | Manual run or `v*` tag | `ubuntu-slim` | Checks secrets first | List of any missing secrets |
| `ship` | Manual run or `v*` tag | `xcode-27` | Yes (US$99/year) | `ios-signed-ipa` (`App.ipa`, `dSYMs.zip`) + TestFlight |

[Pick a free Mac](https://github.com/Meridian-15/pick-a-free-mac) picks `macos-26` or `macos-26-intel` based on queue times. `ship` always uses `xcode-27`, because [starting April 2027 Apple requires App Store Connect uploads to use the iOS 27 SDK and target iOS 15 or later](https://developer.apple.com/app-store/submitting/).

**GitHub Actions pricing (checked December 29, 2026):** Standard runners (`macos-26`, `macos-26-intel`, `xcode-27`, `ubuntu-slim`) are free in public repositories; larger runners are billed even in public repos ([GitHub Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions)). In private repositories, standard macOS runners cost **US$0.062/minute** (`ubuntu-slim` is US$0.002/minute), rounded up to whole minutes ([runner pricing](https://docs.github.com/en/billing/reference/actions-runner-pricing)), drawing first from your monthly included compute allowance (US$12 on Free, about 193 macOS minutes; US$18 on Pro/Team; US$300 on Enterprise Cloud).

## Common Flutter iOS build mistakes

| Mistake | Fix | Source |
| --- | --- | --- |
| **CocoaPods vs. Swift Package Manager** | Prefer SwiftPM-enabled plugins; CocoaPods Trunk went [read-only in December 2026](https://blog.cocoapods.org/). If a plugin still needs CocoaPods, commit `ios/Podfile`. | [Flutter SwiftPM guide](https://docs.flutter.dev/packages-and-plugins/swift-package-manager/for-app-developers) |
| **Deployment target below iOS 15** | Set `IPHONEOS_DEPLOYMENT_TARGET = 15.0;` in `project.pbxproj` (and `platform :ios, '15.0'` in `ios/Podfile` if used). | [Flutter supported platforms](https://docs.flutter.dev/reference/supported-platforms), [Apple submitting](https://developer.apple.com/app-store/submitting/) |
| **Bundle ID mismatch** | `PRODUCT_BUNDLE_IDENTIFIER` on the `Runner` target must match your provisioning profile and App Store Connect record. Verified by `ci/sign-in.sh`. | [Flutter iOS deployment](https://docs.flutter.dev/deployment/ios#register-a-bundle-id) |
| **Missing export compliance** | Set `ITSAppUsesNonExemptEncryption` to `<false/>` in `ios/Runner/Info.plist` if you only use standard OS HTTPS/TLS or no encryption (already set here). | [Apple encryption compliance](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations) |
| **Duplicate build number** | Raise `CFBundleVersion` on each upload (`ci/archive.sh` passes `GITHUB_RUN_NUMBER` automatically). | [Flutter build numbers](https://docs.flutter.dev/deployment/ios#update-the-apps-build-and-version-numbers) |
| **Keychain locks mid-build** | New macOS keychains default to a 300-second timeout. `ci/sign-in.sh` sets a 6-hour timeout (`-t 21600`) and installs profiles in Xcode 16+'s `~/Library/Developer/Xcode/UserData/Provisioning Profiles`. | [GitHub signing docs](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications), [Xcode 16 release notes](https://developer.apple.com/documentation/xcode-release-notes/xcode-16-release-notes) |

## Other ways to build Flutter for iOS without a Mac

Start with the free CI options if you only need builds and TestFlight uploads:

- **GitHub Actions (this template):** Free standard macOS runners on public repos; US$0.062/minute on private repos after your included allowance ([pricing](https://docs.github.com/en/billing/reference/actions-runner-pricing)).
- **Codemagic:** 250 free macOS M2 build minutes a month for individuals (1 team member), with automatic iOS code signing that creates certificates and profiles without a Mac ([code signing](https://docs.codemagic.io/flutter-code-signing/ios-code-signing/)); pay-as-you-go is US$0.095/min on M2 or US$0.114/min on M4 ([pricing](https://codemagic.io/pricing/)).
- **Xcode Cloud:** 25 compute hours a month included with your US$99/year Apple Developer Program membership (100 hours/month for US$49.99) ([Xcode Cloud](https://developer.apple.com/xcode-cloud/), [Flutter CD docs](https://docs.flutter.dev/deployment/cd)). Requires opening the project in Xcode once to configure your first workflow ([Apple workflow guide](https://developer.apple.com/documentation/xcode/configuring-your-first-xcode-cloud-workflow)).
- **Bitrise:** Free Hobby plan with pay-as-you-go scaling, or Starter from US$89/month billed annually (US$99/month monthly) ([pricing](https://bitrise.io/pricing)).

When CI logs and screenshots aren't enough and you need to tap through the app, inspect a layout bug, and rebuild right away, you can rent a whole Mac instead. We're [Roomier](https://roomier.dev/mac/flutter-ios-without-a-mac), and we rent out Macs. Run `npx -y roomier up` in your Flutter project folder on Windows or Linux: it copies your project over, installs what's missing, builds the app, starts it in the iPhone simulator, and saves a screenshot on your computer. You can also open the Mac's desktop in your browser and tap through the simulator there. Each rental is a whole Mac mini M6 in Calgary (12 cores, 16 GB of memory, 245 GB of disk with 130 GB free, macOS 27, with Xcode 27.3 and the iPhone simulator preinstalled) and nobody else is on it. [US$15 a day](https://roomier.dev/mac/order?for=day&from=github), US$59 a week (both end on their own), or US$139 a month, cancel anytime and you only pay for the days you had it ([how it works](https://roomier.dev/docs/macs#run-your-app-on-it)).

**This workflow on a Mac of your own:** it took 11 min 52 s on GitHub's standard Mac and 7 min 41 s on our Mac mini M6. After one changed line, it took 1 min 10 s there without its cache steps. One run each, without the wait for a Mac. Both jobs count. Most of the time on the M6 went into getting Flutter and saving it to GitHub's cache, and the tests and both builds took 65 seconds. [What was the same, and what wasn't](https://github.com/Meridian-15/ios-build-times/blob/main/whole-workflows/README.md). In a private repository, `npx -y roomier runner` connects a [rented M6](https://roomier.dev/mac/order?for=month&from=github), and `runs-on: roomier` sends the job there. In a public one, stay with GitHub's Macs: they're free.

## Optional: your own Mac first (private repositories only)

On a private repo with a self-hosted Mac runner labeled e.g. `my-mac`, set repository variable `MY_MAC=my-mac` and add a fine-grained token (`Administration: Read-only`) as secret `READ_RUNNERS` ([setup](https://github.com/Meridian-15/pick-a-free-mac#your-own-mac-first)). Public repos ignore `MY_MAC` so fork pull requests never touch your machine.

## Pinned versions and what was tried

Checked December 29, 2026: Flutter `3.50.4` / Dart `3.14.4` ([releases](https://storage.googleapis.com/flutter_infra_release/releases/releases_macos.json)), `subosito/flutter-action@v2.24.0` ([release](https://github.com/subosito/flutter-action/releases/tag/v2.24.0)), `actions/checkout@v7.0.1` ([release](https://github.com/actions/checkout/releases/tag/v7.0.1)), `actions/upload-artifact@v7.0.2` ([release](https://github.com/actions/upload-artifact/releases/tag/v7.0.2)), `Meridian-15/pick-a-free-mac@v1.0.1` ([repo](https://github.com/Meridian-15/pick-a-free-mac)), `macos-26` / `macos-26-intel` (macOS 26.7.3, Xcode 26.6; [image](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md)), and `xcode-27` (macOS 27.0.1, Xcode 27.2 finished; [image](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md)).

Verified in [run 52634703091](https://github.com/Meridian-15/flutter-ios-without-a-mac/actions/runs/52634703091) on `macos-26` (Apple silicon, Xcode 26.6, Flutter 3.50.4):

| Job | Result | Time once a Mac started |
| --- | --- | --- |
| `simulator` | Analyzed, ran tests, built, booted iPhone 17 Pro (iOS 26.5), saved `simulator.png` | 9 min 48 s (cold cache) |
| `unsigned` | Built Release `Runner.app` (14.2 MB; zipped 5.8 MB) without signing | 2 min 4 s (cached Flutter) |

- **Tested locally without an Apple account:** `ci/selftest.sh` checks secret validation, certificate/profile matching, isolated 6-hour keychain signing and cleanup, Xcode 27 selection, `project.pbxproj` target-only signing patching, spaced app names, missing Firebase plist detection, and simulator dry-run.
- **Not tried:** Real signing and TestFlight upload (`ship`) require a paid Apple Developer account and have not been run from this template. `macos-26-intel` was not selected in run 52634703091.

---

Made by [Roomier](https://roomier.dev), Meridian 15 Ltd., Calgary, Canada. Questions or corrections: hello@roomier.dev

[MIT License](LICENSE). Not affiliated with Apple, Google, or GitHub. Apple, Xcode, TestFlight, iPhone, and macOS are trademarks of Apple Inc. Flutter is a trademark of Google LLC. GitHub is a trademark of GitHub, Inc.
