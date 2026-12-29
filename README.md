# How do I build and test a Flutter iOS app without a Mac?

Use GitHub Actions macOS runners to test your Flutter app, boot an iPhone simulator, capture a screenshot, and build a signed IPA for TestFlight from Windows or Linux. Standard macOS runners are free in public repositories, and once you add your Apple signing secrets, the same workflow archives with Xcode 27 and uploads to TestFlight.

<img src="docs/simulator.png" width="230" alt="This template's Flutter app in the iPhone simulator, photographed by the workflow on GitHub's Mac">

That's this repository's app on December 29, 2026, photographed by [its own first green run](https://github.com/Meridian-15/flutter-ios-without-a-mac/actions/runs/52634703091).

Need to tap through your app, not just look at a picture of it? `npx -y roomier up` in your project folder, on Windows or Linux, builds it on a Mac you rent and opens it in the iPhone simulator in your browser. A day is US$15 and a month US$139. You can leave a month on any day, and [you only pay for the days you had it](https://roomier.dev/mac/order?for=month).

Every push runs two free jobs without an Apple account: `simulator` (runs `flutter analyze --no-fatal-infos`, `flutter test`, builds for the iOS simulator, launches the app, and saves `simulator.png` as the `ios-simulator-screenshot` artifact) and `unsigned` (compiles a Release `Runner.app` with `flutter build ios --release --no-codesign` and saves `Runner-unsigned.app.zip`). Signing and TestFlight upload run only when you trigger the workflow manually or push a `v*` tag, and fail in a few seconds on Linux if any secret is missing.

## What runs on GitHub's Macs (and what it costs)

| Job | When it runs | Runner label | Needs Apple account? | Output artifact |
| --- | --- | --- | --- | --- |
| `simulator` | Every push and PR | `macos-26` or `macos-26-intel` | No | `ios-simulator-screenshot` (`simulator.png`) |
| `unsigned` | Every push and PR | `macos-26` or `macos-26-intel` | No | `ios-unsigned-app` (`Runner-unsigned.app.zip`) |
| `secrets` | Manual run or `v*` tag | `ubuntu-slim` | Checks secrets first | Clear list of missing secrets |
| `ship` | Manual run or `v*` tag (when secrets exist) | `xcode-27` | Yes (US$99/year) | `ios-signed-ipa` (`App.ipa`, `dSYMs.zip`) + TestFlight |

[Pick a free Mac](https://github.com/Meridian-15/pick-a-free-mac) chooses between `macos-26` (Apple silicon) and `macos-26-intel` for the simulator and unsigned jobs based on which runner queue is starting faster right now. The signing job always uses `xcode-27`, because [starting April 2027 Apple requires iOS apps uploaded to App Store Connect to be built with the iOS 27 SDK](https://developer.apple.com/app-store/submitting/).

**GitHub Actions pricing (checked December 29, 2026):**

- **Public repositories:** Standard GitHub-hosted runners (`macos-26`, `macos-26-intel`, `xcode-27`, `ubuntu-slim`) are free ([GitHub Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions)). Larger runners (`-large`, `-xlarge`) are billed even in public repositories.
- **Private repositories:** Standard macOS runners cost **US$0.062 per minute** (`ubuntu-slim` costs US$0.002 per minute), rounded up to whole minutes ([GitHub Actions runner pricing](https://docs.github.com/en/billing/reference/actions-runner-pricing)). Usage draws from your plan's monthly included compute allowance first (US$12/month on GitHub Free, about 193 standard macOS minutes; US$18/month on Pro and Team; US$300/month on Enterprise Cloud).

## Pinned versions (checked December 29, 2026)

| Component | Pinned version | Source |
| --- | --- | --- |
| Flutter SDK | `3.50.4` (Dart `3.14.4`) | [Flutter releases](https://storage.googleapis.com/flutter_infra_release/releases/releases_macos.json) |
| Simulator & unsigned runners | `macos-26` / `macos-26-intel` (macOS 26.7.3, Xcode 26.6) | [actions/runner-images](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md) |
| Signing & TestFlight runner | `xcode-27` (macOS 27.0.1, Xcode 27.2 finished) | [actions/runner-images](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md) |
| Flutter setup action | `subosito/flutter-action@v2.24.0` | [subosito/flutter-action](https://github.com/subosito/flutter-action/releases/tag/v2.24.0) |
| Checkout & upload actions | `actions/checkout@v7.0.1`, `actions/upload-artifact@v7.0.2` | [actions/checkout](https://github.com/actions/checkout/releases/tag/v7.0.1), [actions/upload-artifact](https://github.com/actions/upload-artifact/releases/tag/v7.0.2) |
| Runner picker | `Meridian-15/pick-a-free-mac@v1.0.1` | [Meridian-15/pick-a-free-mac](https://github.com/Meridian-15/pick-a-free-mac) |

## Quick start (new app)

1. Click **Use this template** at the top of this repository and push to `main`.
2. Open the **Actions** tab. Within a few minutes, download `ios-simulator-screenshot` to see `simulator.png` and `ios-unsigned-app` to confirm the Release iOS build compiled.
3. When you're ready to put it on a real iPhone via TestFlight, change `PRODUCT_BUNDLE_IDENTIFIER` in `ios/Runner.xcodeproj/project.pbxproj` to your own reverse-domain ID, add the secrets below, and run **Actions -> iOS -> Run workflow** (or push a tag like `v1.0.0`).

## Copy-paste steps for an existing Flutter app

If you already have a Flutter project on Windows or Linux:

1. **Make sure `ios/` exists and is committed.** If you created the project without iOS, generate it on Windows or Linux:

```sh
flutter create --platforms=ios .
```

2. **Copy the workflow and scripts** from this repository into yours:

```text
.github/workflows/ios.yml
ci/
```

On Linux, macOS, or Git Bash on Windows, make the scripts executable before committing:

```sh
git update-index --chmod=+x ci/*.sh
```

3. **Match your Flutter version.** Edit `FLUTTER_VERSION` in `.github/workflows/ios.yml` to match `flutter --version` on your machine.
4. **Add the signing hook to `ios/Flutter/Release.xcconfig`** (so manual signing applies only to the `Runner` app target and never breaks CocoaPods or Swift packages):

```text
PROVISIONING_PROFILE_SPECIFIER = $(CI_PROFILE)
```

5. **Push to `main`.** The `simulator` and `unsigned` jobs run immediately without an Apple account. Download `ios-simulator-screenshot` from the run to see your app in an iPhone simulator.

## Signing and TestFlight secrets (no Mac required)

You can generate every file below on Windows (Git Bash or WSL) or Linux. You'll need membership in the [Apple Developer Program](https://developer.apple.com/programs/) (US$99/year).

Until the secrets are added, triggering a manual run or pushing a `v*` tag stops in a few seconds on Linux and tells you which secrets are missing in one plain sentence each.

### 1. Distribution certificate (`CERTIFICATE_P12`, `CERTIFICATE_PASSWORD`)

Generate a private key and Certificate Signing Request (CSR):

```sh
openssl req -new -newkey rsa:2048 -nodes \
  -keyout app.key -out app.csr \
  -subj "/emailAddress=you@example.com/CN=Your Name/C=US"
```

Upload `app.csr` at [Apple Certificates](https://developer.apple.com/account/resources/certificates/add), pick **Apple Distribution**, and download `distribution.cer`. Convert it to `.p12` and save both secrets:

```sh
openssl x509 -inform der -in distribution.cer -out distribution.pem
openssl pkcs12 -export -legacy -inkey app.key -in distribution.pem -out certificate.p12
base64 < certificate.p12 | gh secret set CERTIFICATE_P12
gh secret set CERTIFICATE_PASSWORD
```

Keep `-legacy` with OpenSSL 3 so macOS can read the `.p12`. Keep `app.key` out of Git; Apple doesn't store a copy.

### 2. Provisioning profile (`PROVISIONING_PROFILE`)

Register your exact `PRODUCT_BUNDLE_IDENTIFIER` under [Identifiers](https://developer.apple.com/account/resources/identifiers/add/bundleId), then create an **App Store Connect** profile under [Profiles](https://developer.apple.com/account/resources/profiles/add) using that Bundle ID and distribution certificate. Download `profile.mobileprovision` and save it:

```sh
base64 < profile.mobileprovision | gh secret set PROVISIONING_PROFILE
```

### 3. App Store Connect API key for TestFlight (`APP_STORE_KEY`, `APP_STORE_KEY_ID`, `APP_STORE_ISSUER_ID`)

Create the app record in [App Store Connect](https://appstoreconnect.apple.com/apps), then create a key under [Integrations -> App Store Connect API](https://appstoreconnect.apple.com/access/integrations/api) with the **App Manager** role. Download the `.p8` file (Apple only lets you download it once) and save the three secrets:

```sh
gh secret set APP_STORE_KEY < AuthKey_XXXXXXXXXX.p8
gh secret set APP_STORE_KEY_ID
gh secret set APP_STORE_ISSUER_ID
```

Now open **Actions -> iOS -> Run workflow**, tick **Upload signed IPA to TestFlight**, and run it (or push a tag like `v1.0.0`).

## Common mistakes that actually break Flutter iOS builds

| Mistake | What happens | How to fix it | Reference |
| --- | --- | --- | --- |
| **CocoaPods vs. Swift Package Manager** | Older iOS plugins still require CocoaPods, while CocoaPods Trunk became [read-only in December 2026](https://blog.cocoapods.org/). Missing `ios/Podfile` or outdated pods break `xcodebuild`. | Prefer plugins that support Swift Package Manager. If a plugin still requires CocoaPods, commit `ios/Podfile` and pin a compatible platform version. | [Flutter: Swift Package Manager for app developers](https://docs.flutter.dev/packages-and-plugins/swift-package-manager/for-app-developers) |
| **Minimum iOS version too low** | Flutter 3.50 drops iOS 14 and earlier, and starting April 2027 Apple requires App Store uploads to target iOS 15+ and build with the iOS 27 SDK. Plugins often require iOS 15 or newer too. | Set `IPHONEOS_DEPLOYMENT_TARGET = 15.0;` (or higher if a plugin requires it) in `ios/Runner.xcodeproj/project.pbxproj`, and match `platform :ios, '15.0'` if you have an `ios/Podfile`. | [Flutter: Supported platforms](https://docs.flutter.dev/reference/supported-platforms), [Apple: Submitting apps](https://developer.apple.com/app-store/submitting/) |
| **Bundle ID mismatch** | Signing fails when `PRODUCT_BUNDLE_IDENTIFIER` doesn't match the App ID in your provisioning profile or App Store Connect record. | Check `PRODUCT_BUNDLE_IDENTIFIER` in `ios/Runner.xcodeproj/project.pbxproj` (not the `.RunnerTests` target). `ci/sign-in.sh` verifies this before building. | [Flutter: Register a Bundle ID](https://docs.flutter.dev/deployment/ios#register-a-bundle-id) |
| **Missing export compliance** | TestFlight holds every uploaded build at "Missing Compliance" until you answer encryption questions manually in App Store Connect. | Add `<key>ITSAppUsesNonExemptEncryption</key><false/>` to `ios/Runner/Info.plist` if your app only uses standard OS HTTPS/TLS or no encryption (use `<true/>` if you ship custom or non-exempt encryption). Already included in this template. | [Apple: Complying with Encryption Export Regulations](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations) |
| **Duplicate build number** | App Store Connect rejects uploads that reuse a `CFBundleVersion` already uploaded for the same version string. | Raise the build number on every upload. `ci/archive.sh` passes `--build-number="${GITHUB_RUN_NUMBER:-1}"` automatically. | [Flutter: Update build and version numbers](https://docs.flutter.dev/deployment/ios#update-the-apps-build-and-version-numbers) |
| **Keychain lock after 5 minutes (`errSecInternalComponent`)** | A new macOS keychain locks after 300 seconds, causing `codesign` to fail on longer Flutter release builds. | Unlock and set a long timeout (`security set-keychain-settings -u -t 21600`). Handled automatically in `ci/sign-in.sh`. | [GitHub: Installing an Apple certificate on macOS runners](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications) |

## Other ways to build Flutter for iOS without a Mac

Start with the free CI options if you just need builds and TestFlight uploads:

- **GitHub Actions (this template):** Free on standard macOS runners in public repositories; US$0.062/minute in private repositories after your plan's monthly compute allowance ([pricing](https://docs.github.com/en/billing/reference/actions-runner-pricing)).
- **Codemagic:** 250 free build minutes a month for individuals (not teams), with browser-based automatic iOS code signing that creates certificates and profiles without a Mac ([code signing docs](https://docs.codemagic.io/flutter-code-signing/ios-code-signing/)); pay-as-you-go after that is US$0.095/min on Mac mini M2 or US$0.114/min on Mac mini M4 ([pricing](https://codemagic.io/pricing/)). Usually the easiest choice for Flutter developers who don't want to manage `.p12` files themselves.
- **Xcode Cloud:** 25 compute hours a month included with your US$99/year Apple Developer Program membership (100 hours/month for US$49.99), wired directly into App Store Connect ([Xcode Cloud](https://developer.apple.com/xcode-cloud/), [Flutter CD docs](https://docs.flutter.dev/deployment/cd)). Requires Xcode once for initial workflow setup.
- **Bitrise:** Free Hobby plan for individuals with pay-as-you-go scaling, or Starter from US$89/month billed annually (US$99/month monthly) for small teams ([pricing](https://bitrise.io/pricing)).

When CI screenshots and logs aren't enough, like when you need to tap through your app, track down a layout fault, change code, and look again right away, you can rent a whole Mac instead. We're [Roomier](https://roomier.dev/mac/flutter-ios-without-a-mac), and we rent out Macs. Run `npx -y roomier up` in your Flutter project folder on Windows or Linux: it copies the project over, installs Flutter in the version you use, builds the app, starts it in the iPhone simulator and saves a picture on your computer. You also see it on the Mac's desktop in your browser. It's a whole Mac mini M6 in Calgary with 12 cores, 16 GB of memory and 130 GB of free disk, Xcode 27.3 and the iPhone simulator are already on it, and nobody else is. US$15 a day, US$59 a week or US$139 a month, and you only pay for the days you had it ([how it works](https://roomier.dev/docs/macs#run-your-app-on-it)).

## Optional: use your own Mac first (private repositories only)

If you have a spare Mac on a private repository, add it as a self-hosted runner with a custom label like `my-mac`, set repository variable `MY_MAC=my-mac`, and add a fine-grained token with `Administration: Read-only` as secret `READ_RUNNERS` ([setup guide](https://github.com/Meridian-15/pick-a-free-mac#your-own-mac-first)). Public repositories ignore `MY_MAC` automatically so untrusted pull requests can't run on your machine.

## What was tried, and what wasn't

Checked on December 29, 2026, in [run 52634703091](https://github.com/Meridian-15/flutter-ios-without-a-mac/actions/runs/52634703091) on GitHub's `macos-26` (Apple silicon, Xcode 26.6, Flutter 3.50.4):

| Job | What it did | Took, once it had a Mac |
| --- | --- | --- |
| `simulator` | Analyzed, ran the tests, built the app, started it on an iPhone 17 Pro with iOS 26.5 and took the picture above | 9 min 48 s, with nothing in the cache |
| `unsigned` | Built the Release app for a real iPhone, 14.2 MB, without signing it | 2 min 4 s, with Flutter in the cache |

- **Tested without an Apple account:** `ci/selftest.sh` goes through the missing secrets, the certificate and profile checks, the keychain, the choice of Xcode and the cleanup.
- **Not tried:** signing with a real certificate and the upload to TestFlight (`ship`). Both take a paid Apple Developer account, and we haven't run them from this template. `macos-26-intel` wasn't chosen in this run either.

---

Made by [Roomier](https://roomier.dev), Meridian 15 Ltd., Calgary, Canada. Questions or corrections: hello@roomier.dev

[MIT License](LICENSE). Not affiliated with Apple, Google, or GitHub. Apple, Xcode, TestFlight, iPhone, and macOS are trademarks of Apple Inc. Flutter is a trademark of Google LLC. GitHub is a trademark of GitHub, Inc.
