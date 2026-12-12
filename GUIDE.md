# iOS kit: build and test iPhone apps from Windows or Android, for free

You don't need a Mac or an iPhone. Apple's tools only run on macOS, so this kit borrows Macs and iPhones in the cloud and you control everything from a web browser.

What you get:

- **Every time you change your code:** a free cloud Mac builds your app, runs it on the iOS Simulator (Apple's own iOS, running on that Mac), taps through it with a test, and gives you a **video**, **screenshots** and **logs** to download.
- **Real iPhone (optional):** one click runs the same test on a **physical iPhone** in Google's Firebase Test Lab, with a video of the run.
- **Tap it yourself (optional):** the app is sent to Appetize, so you can open it in Chrome on Windows or Android and use it with your mouse or finger.

The plain truth, up front: nothing free lets you remote-control a real iPhone by hand. You get real iPhones running your test automatically (Firebase), and real iOS that you tap yourself in a browser (Appetize, which runs Apple's simulator on a Mac).

---

## 1. What it costs: nothing, within these limits

Checked on 12 December 2026 on each service's own site. These can change, so glance at them again if something stops.

| Service | What's free | Card needed? |
|---|---|---|
| GitHub Actions (cloud Mac) | **Public repo:** unlimited. **Private repo:** $12 of usage a month, and a Mac minute costs $0.062, so about 190 Mac minutes (roughly 12 to 15 runs of this kit). | No |
| Firebase Test Lab (real iPhone) | Free "Spark" plan: 5 runs a day on physical devices. Google is shutting Test Lab down on **30 September 2027**. | No |
| Appetize (tap the app in a browser) | 30 minutes a month, 3 minutes per session. | No |
| Codemagic (backup cloud Mac) | 500 Mac minutes a month on a personal account. | No |

**Public or private repo?** Public means unlimited free Mac time, but anyone can see your code. Pick private if the code is secret and you're fine with about 12 runs a month (or use Codemagic, part 5).

---

## 2. The files in this repo

Everything is already here, so there's nothing to upload:

- `project.yml`, `App/` and `UITests/`: a small sample app and its UI test.
- `ci/config.env`: the settings (which project, which scheme, which simulator).
- `ci/ios.sh`: the script the cloud Mac runs.
- `.github/workflows/ios.yml`: the "iOS simulator" run.
- `.github/workflows/real-iphone.yml`: the "Real iPhone" run.
- `codemagic.yaml`: the same simulator run on Codemagic (part 5).

To edit a file from a phone or PC, open it on GitHub and tap the pencil.

---

## 3. Run it and see the results

Every change you commit starts a run. To start one by hand: open the **Actions** tab > **iOS simulator** (left side) > **Run workflow** > **Run workflow**.

If GitHub asks you to enable Actions on the Actions tab, press the green button to allow them.

A run takes about 10 to 20 minutes. When it finishes:

1. Open the run (a green tick means the test passed, a red cross means something failed).
2. The top of the page shows a short summary: which simulator, which Xcode, and whether the test passed.
3. Scroll down to **Artifacts** and download **ios-results**.
   - **Windows:** double-click the zip.
   - **Android:** open it with the Files app and tap **Extract**.

Inside you'll find:

- `simulator-run.mp4`: a video of the iPhone simulator screen while the test taps through the app.
- `screenshots/ui-test/`: a picture at each step of the test.
- `screenshots/app-launch.png`: the app right after it opens.
- `test.log` and `build.log`: the full output if something failed.
- `app-simulator.zip`: the built app, the same file that goes to Appetize.
- `TestResults.xcresult`: Apple's own result bundle (only readable on a Mac, so ignore it).

---

## 4. Real iPhone (Firebase Test Lab), optional

This runs your UI test on a physical iPhone in a Google data centre and records a video. Do the setup once:

1. Go to **console.firebase.google.com**, sign in with a Google account, and press **Create a project**. Stay on the free Spark plan. Google Analytics isn't needed.
2. Note your **Project ID**: gear icon > **Project settings** > General.
3. Go to **console.cloud.google.com**, pick the same project at the top, and open **APIs & Services > Library**. Search for and enable **Cloud Testing API** and **Cloud Tool Results API**.
4. Still in Google Cloud, open **IAM & Admin > Service Accounts** > **Create service account**. Name it `github-ios`, press **Create and continue**, give it the role **Editor**, and press **Done**.
5. Open that service account > **Keys** > **Add key > Create new key > JSON**. A `.json` file downloads. It's a password to your Google project, so keep it private.
6. In your GitHub repo: **Settings > Secrets and variables > Actions > New repository secret**. Add two secrets:
   - `FIREBASE_PROJECT_ID`: your Project ID.
   - `FIREBASE_SERVICE_ACCOUNT_JSON`: open the `.json` file in Notepad (or a text viewer on Android), copy **all** of it, and paste it in.
7. Delete the `.json` file from your computer or phone once it's saved in GitHub.

To run it: **Actions > Real iPhone > Run workflow**. Leave **Device** blank for Test Lab's default iPhone, or pick one: the log lists the models, and you write it like `model=iphone15pro,version=18.0`.

Results: download **real-iphone-results**. It holds `firebase.log` and a `firebase-results` folder with the video and test output. The log also has a link to the run in the Firebase console, where you can watch the video in your browser.

**Two honest caveats:**

- Firebase's guide asks for a build signed with an Apple developer certificate, and says Test Lab then re-signs it with its own. You can't make that certificate without a Mac or a paid Apple account, so the kit signs the build "ad-hoc" (a signature that needs no account). I couldn't test whether Test Lab accepts that. If the run fails with a signing error, part 7 explains your options.
- The free plan allows 5 physical-device runs a day. Google's page doesn't list iOS separately, so I expect iOS counts toward that 5.

---

## 5. Tap the app in your browser (Appetize), optional

1. Sign up free at **appetize.io** (no card).
2. In your Appetize account settings, generate an **API token** and copy it.
3. In GitHub: **Settings > Secrets and variables > Actions > New repository secret**, name `APPETIZE_API_TOKEN`, paste the token.
4. Run **iOS simulator** again. When it finishes, the run summary says how to open the app.
   - Private repo: the summary shows the direct link.
   - Public repo: the link isn't printed (anyone could see it and use up your minutes). Sign in at appetize.io and open the app from your Apps page.
5. Optional: copy the app's **public key** from Appetize into a secret named `APPETIZE_PUBLIC_KEY`. Then each run updates the same app and the link stays the same, instead of adding a new app every run.

Remember the free limit: 30 minutes a month and 3 minutes per session.

### Private repo and out of GitHub minutes? Use Codemagic

Codemagic gives personal accounts 500 free Mac minutes a month and works with private repos. Sign up at codemagic.io with your GitHub account, add the repo, and it picks up `codemagic.yaml` from the kit. Start a build of **iOS simulator**; the video, screenshots and logs show up under the build's **Artifacts**. Appetize and the real-iPhone run are only set up for GitHub.

---

## 6. Use your own app

The kit works with a normal Xcode project (Swift or Objective-C, SwiftUI or UIKit).

1. Put your app's folder (the one with `MyApp.xcodeproj` or `MyApp.xcworkspace`) at the top level of the repo, next to `ci` and `.github`.
2. Delete the sample: `project.yml`, `App/` and `UITests/`.
3. Edit `ci/config.env` (on GitHub, open the file and tap the pencil):
   - `XCODEGEN_SPEC=""`
   - `PROJECT="MyApp.xcodeproj"`, or `WORKSPACE="MyApp.xcworkspace"` if you use CocoaPods.
   - `SCHEME="MyApp"`, the scheme name. The run log prints every scheme it can see under "Schemes available".
   - `RUN_TESTS="0"` if your app has no test target yet. You still get the build, a launch screenshot, the video and the Appetize upload.
4. Commit. The next run builds your app.

Things that trip people up:

- **Scheme not found:** in Xcode, schemes have to be marked "Shared" to exist outside your own Mac. If your project came from someone else, ask them to share the scheme. Or describe the project in a `project.yml` like the sample's, which always works because the kit generates the project from it.
- **Real iPhone runs need a UI test target.** The easiest way to get one without a Mac is the sample's route: copy `UITests/` and the `SampleAppUITests` part of `project.yml` into a `project.yml` for your app.
- **Flutter and React Native** need their own build steps (like `flutter build ios`) before this. The kit doesn't cover those.
- **Bundle ID:** Firebase gives your app its own bundle ID while testing, so App Groups and other features tied to your Apple account won't work there.

---

## 7. When something fails

Open the failed run, tap the red step, and read the last 30 lines. Then:

- **"Set PROJECT or WORKSPACE" / "not found":** the names in `ci/config.env` don't match your files exactly (capital letters count).
- **"No iPhone simulator found":** leave `SIM_DEVICE` blank, or copy a name exactly as it appears in the log.
- **Build failed:** download `ios-results` and search `build.log` for `error:`. It's a normal Swift compile error, the same as you'd see in Xcode.
- **Test failed:** watch `simulator-run.mp4` and check the screenshots to see where it stopped.
- **Real iPhone run, signing or "invalid app" error:** Test Lab didn't accept the ad-hoc signed build. Fixing that needs an Apple development certificate, which needs a Mac or the paid Apple Developer Program ($99 a year). Until then, use the simulator results and Appetize.
- **Real iPhone run, "quota" error:** you've used today's 5 free runs. Try again tomorrow.
- **Real iPhone run, permission error:** check that both APIs in part 4 step 3 are enabled and that the service account has the Editor role.
- **Appetize upload failed with 401 or 403:** the token secret is wrong or was revoked. Make a new token.
- **Private repo runs stopped:** you've used the month's free GitHub Mac minutes. Wait for next month, make the repo public, or use Codemagic.

---

## 8. Limits you should know

- **Only apps you build yourself.** You can't install App Store or TestFlight apps on any of this.
- **Simulator isn't a phone.** No camera, no real SIM or phone calls, and speed doesn't match a real iPhone. Use the Firebase run when it matters that it's real hardware.
- **Features tied to a paid Apple account** (Sign in with Apple, iCloud, Apple Pay, App Groups) won't work on the Firebase iPhones, and some don't work in the simulator either. Push notifications and VPN are the exceptions Firebase supports.
- **Publishing to the App Store** needs the paid Apple Developer Program. This kit is for building and testing.
- **Firebase Test Lab closes on 30 September 2027.** Google's replacement (Developer Device Platform) is paid.
- **GitHub's rules:** Actions are for building and testing your software, which is exactly what this does.

### What was checked before you got this

I couldn't run a Mac, so the kit hasn't run on real Xcode yet. What I did check:

- Both GitHub workflows pass `actionlint` and `shellcheck` with no warnings, and every YAML file parses.
- Both Swift files parse cleanly with a Swift grammar. They haven't been compiled.
- The build script ran end to end with stand-in versions of Apple's tools: passing tests, failing tests (the run correctly fails), build-only mode, and the real-iPhone packaging step.

Not checked: a real Xcode build, the real simulator recording, Firebase accepting the ad-hoc signed build, and the Appetize upload. Your first run is the real test. If it fails, the log will say why.

---
