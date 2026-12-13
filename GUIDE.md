# iOS kit: build and test iPhone apps from Windows or Android, for free

You don't need a Mac or an iPhone. Apple's tools only run on macOS, so this kit borrows Macs and iPhones in the cloud and you control everything from a web browser.

What you get:

- **Every time you change your code:** a free cloud Mac builds your app, runs it on the iOS Simulator (Apple's own iOS, running on that Mac), taps through it with a test, and gives you a **video**, **screenshots** and **logs** to download.
- **Real iPhone (optional):** one click runs the same test on a **physical iPhone** in Google's Firebase Test Lab, with a video of the run.
- **Tap it yourself (optional):** the app is sent to Appetize, so you can open it in Chrome on Windows or Android and use it with your mouse or finger.
- **Live iPhone:** one click turns on an iPhone simulator with your app open, and you see and tap it from Chrome on Windows or Android, for up to 5.5 hours at a time (part 9).

The plain truth, up front: nothing free lets you remote-control a real iPhone by hand. You get real iPhones running your test automatically (Firebase), and real iOS that you tap yourself in a browser (Live iPhone or Appetize, both running Apple's simulator on a Mac).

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
- `.github/workflows/live.yml`, `ci/live.sh`, `ci/live_server.py` and `ci/live_selftest.py`: the "Live iPhone" run (part 9).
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
- **GitHub's rules:** Actions are for building and testing your software, which is what the test runs do. Long Live iPhone sessions are a grey area (part 9).

### What was checked before you got this

These ran for real on GitHub's free Mac on 12 December 2026:

- **iOS simulator run:** the sample app built and its UI test passed on an iPhone Air simulator.
- **Live iPhone run:** it built the app, turned on the iPhone, signed in with a test password from the secret, got the screen picture, sent a tap through the web page and saw the app's counter go from 0 to 1. The web link answered from the internet. I then stopped the run and deleted the test password.
- Every workflow passes `actionlint` and `shellcheck`, and the live server was tested for wrong passwords, missing passwords and bad input.

Not checked: Firebase accepting the build on a real iPhone, the Appetize upload, and the live page in a normal phone browser (my own browser can't open those links). Your first session is that last check.

---

## 9. Live iPhone: see and tap it yourself in your browser

This turns on an iPhone simulator on a free cloud Mac, opens your app on it, and gives you a web link. Open the link in Chrome on Windows or Android, enter your password, and you see the iPhone's screen and can tap, swipe and type on it. It's Apple's own iOS in the simulator, the same as in part 3, with no 3-minute limit.

### Set your password once (works from a phone browser)

1. Signed in to the GitHub account that owns this repo, open https://github.com/sadaje/ios-kit/settings/secrets/actions/new
   (or: repo page > **Settings** > **Secrets and variables** > **Actions** > **New repository secret**. On a phone, if you don't see Settings, pick **Desktop site** in your browser's menu.)
2. **Name:** `LIVE_PASSWORD`
3. **Secret:** a password of at least 10 characters that you don't use anywhere else. 16 or more random letters and numbers is best, because anyone who finds the link can try to guess it.
4. Press **Add secret**.

GitHub keeps it hidden. Nobody can read it back, you included, and it never shows in the run's log. To change it, open the same Secrets page and press the pencil next to LIVE_PASSWORD.

### Start a session

1. Repo page > **Actions** > **Live iPhone** (on a phone, tap **All workflows** first) > **Run workflow**.
2. If you like, change **How many minutes to keep it on** (1 to 330, default 60).
3. Press the green **Run workflow**.

If the secret is missing or too short, the run stops at its first step and says so.

### Open it

1. Open the new run. After about 5 to 15 minutes (the app is built first), its **Summary** shows "Live iPhone is on" with a link ending in `trycloudflare.com` or `lhr.life`. The same link is in the log of the last step.
2. Open the link in Chrome, enter your password and press **Open**. If it doesn't load yet, wait a minute and reload.
3. **Tap:** click or touch the screen. **Swipe:** drag. **Type:** tap a text field on the iPhone, write in the box under it and press **Send**. **Home** goes to the home screen.

The picture updates a few times a second, so it's slower than a real phone. It's fine for testing, not for games.

### Stop it

Open the run and press **Cancel workflow**. It also stops by itself after the minutes you chose. GitHub ends any job after 6 hours, so 330 minutes is the most.

### Good to know

- **The link is public, the iPhone isn't.** The link shows in the public log, but it only opens the password page. Nothing else works without the password.
- **The link changes every session.** It comes from Cloudflare's free quick links, which need no account. Cloudflare says they're for testing and gives no uptime promise, and sometimes refuses with "too many requests". The run then keeps trying for about 10 minutes, and also tries a second free service, localhost.run, whose links end in `lhr.life`. If the link drops or changes, the run adds the new one to the Summary.
- **GitHub could object.** GitHub's Actions are meant for building and testing software. A long live session on its free Macs is closer to using it as a remote computer, and GitHub could treat that as misuse and limit or flag the account. Keep sessions as short as you need and stop them when you're done.
- **It checks itself first.** Before the link appears, the run signs in with your password, taps the sample app once and looks for the counter to change. "Self-test passed" in the log means it all works, and the sample app will show "Taps: 1" when you open it. With your own app, the tap check is skipped and only the sign-in and the picture are checked.
- **One at a time.** A second Live iPhone run waits until the first one ends.
- **Your own app:** once part 6 is set up, this run opens your app instead of the sample.
