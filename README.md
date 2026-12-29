# ImmortalizerJailed

Version **4.0.0**. A jailed iOS tweak version of Immortalizer that keeps apps running in the background. It is a dylib
injected into an IPA so no jailbreak and no TrollStore required. Works with livecontainer guest apps too.

V4 is a complete rewrite, targets iOS 14+

## What it does

ImmortalizerJailed combines four independent mechanisms:

1. **Scene filtering** — keeps the app's in-process `UIScene` foreground by
   filtering the settings diff sent to `FBSWorkspaceScenesClient`. The check is
   typed (`BSSettings`).
2. **Lifecycle suppression** — hides resign-active/background notifications from
   the app, which stops iOS 26/27 apps from pausing themselves. On by default.
3. **Pause shield** — blocks automatic `AVPlayer`/`AVAudioPlayer` pauses during
   the background transition and blocks `AVAudioSession setActive:NO` while
   backgrounded. Btw this shouldn't affect existing playback on an app.
4. **Mode** — a silent `AVAudioEngine` source node (or an opt-in PiP,
   location mode) keeps the process eligible to run.

## Requirements

- A jailed iOS device, iOS 14 or newer.
- An IPA you are allowed to modify and sign.
- **`UIBackgroundModes = audio` in the target app's `Info.plist`** for reliable
  background execution. The system reads this key at launch, so a dylib cannot
  add it at runtime.
- A signer that can inject a dylib: Feather, ESign, Sideloadly, or TrollFools.

Many media and streaming apps already declare `audio`. Check the Diagnostics
to figure out. If it says `Missing`, then you gotta patch the IPA. YOU CAN'T SKIP THIS BTW.

## Install

1. Build the dylib, or use GitHub Actions.
2. Patch the IPA (if necessary) so the app declares the audio background mode (or whatever the hell you have chosen):

   ```sh
   ./tools/patch-ipa.sh MyApp.ipa
   ```

   To enable the optional Location mode:

   ```sh
   ./tools/patch-ipa.sh MyApp.ipa --location
   ```

3. Inject `.dylib` with your signer and sign the patched IPA.
4. Install and open the app. A floating button appears on the right edge.

The patch script only edits `Info.plist`. Your signer still injects and re-signs
the dylib.

## Usage (really..)

- **Tap the floating button** to immortalize or release the app.
- **Drag** it to move; it snaps to the nearest edge.
- **Leave it alone for four seconds** and it docks into a small edge grip.
  Tap the grip to bring it back.
- **Long-press** the floating button to open the control sheet.

### Modes

| Mode | Requirement | Notes |
|---|---|---|
| Auto | — | Picks the best available option |
| App audio | `audio` mode + active playback session | No silent engine is added; falls back if the session becomes inactive. The app must actually render audio |
| Silent audio | `audio` mode | One `AVAudioEngine` with a zero-filled source node |
| Picture in Picture | `audio` mode, iOS 15+ | Visible PiP window; opt-in. Armed while foreground, starts when you leave the app |
| Location | `location` mode + When-In-Use usage string | Low-power updates; opt-in, battery cost. Started during the inactive transition; grant permission in the foreground |
| Background task | — | Time-limited fallback, not indefinite |

If a mode cannot start, Immortalizer walks down the ladder automatically
and records the failure in the log and the `Last error` diagnostic row.

## Language

Supports English and ten additional languages. Arabic uses a right-to-left layout.

To contribute translations, edit the JSON values described in
[Translations/README.md](Translations/README.md), validate them, then rebuild.
All strings are embedded in the dylib. Keep in mind.

## Diagnostics

Get the logs. If the report says `Audio mode: Missing`, patch the IPA with
`tools/patch-ipa.sh` and reinstall.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `Audio mode: Missing` | Patch the IPA with `tools/patch-ipa.sh`, then re-sign. |
| App still suspends after a few minutes | Check the recent log for `silent audio engine started` and any audio interruptions. Some apps stop their own audio after the 5 s pause shield. If you selected `App audio`, try `Silent audio`. |
| App loses state when backgrounded | Turn off **Aggressive lifecycle suppression**. |
| Notifications do not appear while backgrounded | First verify push works in the same signed app with Immortalizer disabled. APNs still needs valid entitlements and registration. The presentation hook preserves the app delegate’s processing while requesting background banners. |
| PiP never appears | PiP needs iOS 15+, the `audio` background mode, and is armed while the app is in the foreground. Select **Picture in Picture**, then leave the app. Diagnostics should show `PiP possible: Yes` before you background. If it stays `No`, try another mode. |
| Location row is dimmed | Use `--location` to add the location background mode and its usage description. Grant permission while the app is foregrounded. |
| floating button does not appear | The app may create its window late. Wait a few seconds, or reopen the app. Check the log for `floating button attached to scene`. |

## Known limits

- Without a declared background mode in app's plist, tweak won't work.
- Suppressing lifecycle notifications can cause apps that save state on
  background to lose state. Use the toggle if that happens.
- PiP is visible and can be closed by the user.
- Location mode uses more battery and requires permission.

## License

GPL-3.0. See `LICENSE`.
