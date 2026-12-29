# ImmortalizerJailed

Version **4.0.0**. A jailed iOS tweak version of Immortalizer that keeps apps running in the background. It is a dylib
injected into an IPA — no jailbreak and no TrollStore required.

V4 is a complete rewrite, targets iOS 14+

## What it does

Immortalizer combines four independent mechanisms:

1. **Scene filtering** — keeps the app's in-process `UIScene` foreground by
   filtering the settings diff sent to `FBSWorkspaceScenesClient`. The check is
   typed (`BSSettings`).
2. **Lifecycle suppression** — hides resign-active/background notifications from
   the app, which stops iOS 26/27 apps from pausing themselves. On by default.
3. **Pause shield** — blocks automatic `AVPlayer`/`AVAudioPlayer` pauses during
   the background transition and blocks `AVAudioSession setActive:NO` while
   backgrounded.
4. **Keepalive** — a silent `AVAudioEngine` source node (or an opt-in PiP,
   location strategy) keeps the process eligible to run.

## Requirements

- A jailed iOS device, iOS 14 or newer.
- An IPA you are allowed to modify and sign.
- **`UIBackgroundModes = audio` in the target app's `Info.plist`** for reliable
  background execution. The system reads this key at launch, so a dylib cannot
  add it at runtime.
- A signer that can inject a dylib: Feather, ESign, Sideloadly, or TrollFools.

Many media and streaming apps already declare `audio`. Check the Diagnostics
sheet (`Audio mode: Declared`); if it says `Missing`, patch the IPA.

## Install

1. Build the dylib, or download the artifact from GitHub Actions.
2. Patch the IPA so the app declares the audio background mode:

   ```sh
   ./tools/patch-ipa.sh MyApp.ipa
   ```

   To enable the optional Location strategy:

   ```sh
   ./tools/patch-ipa.sh MyApp.ipa --location
   ```

3. Inject `ZImmortalizerJailed.dylib` with your signer and sign the patched IPA.
4. Install and open the app. A floating orb appears on the right edge.

The patch script only edits `Info.plist`. Your signer still injects and re-signs
the dylib.

## Using it

- **Tap the orb** to immortalize or release the app.
- **Drag** it to move; it snaps to the nearest edge.
- **Leave it alone for four seconds** and it docks into a small edge grip.
  Tap the grip to bring it back.
- **Long-press** the orb to open the control sheet.
- **VoiceOver**: the orb and grip are buttons with an “Open settings” custom
  action.

### Control sheet

- **Immortalize** — the main switch.
- **Keepalive strategy** — `Auto`, `App audio`, `Silent audio`,
  `Picture in Picture`, `Location`. Tap a dimmed strategy to see its requirements.
- **Aggressive lifecycle suppression** — on by default. Turn it off if an app
  loses state when backgrounded.
- **Diagnostics** — hook status, environment, audio state, and a recent log.

### Strategies

| Strategy | Requirement | Notes |
|---|---|---|
| Auto | — | Picks the best available option |
| App audio | `audio` mode + active playback session | No silent engine is added; falls back if the session becomes inactive. The app must actually render audio |
| Silent audio | `audio` mode | One `AVAudioEngine` with a zero-filled source node |
| Picture in Picture | `audio` mode, iOS 15+ | Visible PiP window; opt-in. Armed while foreground, starts when you leave the app |
| Location | `location` mode + When-In-Use usage string | Low-power updates; opt-in, battery cost. Started during the inactive transition; grant permission in the foreground |
| Background task | — | Time-limited fallback, not indefinite |

If a strategy cannot start, Immortalizer walks down the ladder automatically
and records the failure in the log and the `Last error` diagnostic row.

## Language

Open the control sheet and tap **Language**. Choose System language, English,
or one of ten additional languages. Arabic uses a right-to-left layout. The
language setting applies to Immortalizer’s interface.

To contribute translations, edit the JSON values described in
[Translations/README.md](Translations/README.md), validate them, then rebuild.
All strings are embedded in the dylib; injection needs no resource bundle.

## Updates

The control sheet offers **Check for updates** and an **Automatic update
checks** switch, off by default. Opting in checks the public GitHub latest-release
API at most once per day while the app is active. Manual checks have a
one-minute cooldown; GitHub rate limits are respected.

Checks contact `api.github.com` and send the tweak version in a User-Agent.
No GitHub token is required and no app identifiers or diagnostic logs are sent.
The latest valid release tag is cached per injected app. An available update
opens the GitHub release page; download the dylib and inject/sign the app again.
The tweak does not install updates itself.

## Verify it works

1. Open **Diagnostics** and confirm `Audio mode: Declared` and
   `Scene filtering: Installed`.
2. Enable **Immortalize**, select **Silent audio**, then go to the Home Screen.
3. Return after a few minutes. Check that the app resumes where you left it.
4. In the recent log, look for `physicalBackground = 1`,
   `silent audio engine started`, and a foreground transition after you returned.
   The live rows should now show `Physical background: No` and
   `Silent engine: Stopped`.

If the app relaunched, copy the diagnostics report and include the selected
strategy and how long the app was in the background.

## Diagnostics

Long-press the orb, open **Diagnostics**, then use **Copy** or **Share** before
filing an issue. The report includes iOS version, device, bundle ID, declared
background modes, hook status, audio session state, and the recent log.

If the report says `Audio mode: Missing`, patch the IPA with
`tools/patch-ipa.sh` and reinstall.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `Audio mode: Missing` | Patch the IPA with `tools/patch-ipa.sh`, then re-sign. |
| App still suspends after a few minutes | Check the recent log for `silent audio engine started` and any audio interruptions. Some apps stop their own audio after the 5 s pause shield. If you selected `App audio`, try `Silent audio`. |
| App loses state when backgrounded | Turn off **Aggressive lifecycle suppression**. |
| Notifications do not appear while backgrounded | First verify push works in the same signed app with Immortalizer disabled. APNs still needs valid entitlements and registration. The presentation hook preserves the app delegate’s processing while requesting background banners. |
| PiP never appears | PiP needs iOS 15+, the `audio` background mode, and is armed while the app is in the foreground. Select **Picture in Picture**, then leave the app. Diagnostics should show `PiP possible: Yes` before you background. If it stays `No`, try another strategy. |
| Location row is dimmed | Use `--location` to add the location background mode and its usage description. Grant permission while the app is foregrounded. |
| Orb does not appear | The app may create its window late. Wait a few seconds, or reopen the app. Check the log for `orb attached to scene`. |

## Known limits

- Without a declared background mode in app's plist, no keepalive can guarantee execution.
- Suppressing lifecycle notifications can cause apps that save state on
  background to lose state. Use the toggle if that happens.
- PiP is visible and can be closed by the user.
- Location keepalive costs battery and requires permission.
- Private APIs can change again. Every hook is guarded and logged, and the
  diagnostics report shows which hooks installed.

## License

GPL-3.0. See `LICENSE`.
