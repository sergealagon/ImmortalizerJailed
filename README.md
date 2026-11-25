# ImmortalizerJailed

A jailed iOS tweak that keeps apps running in the background. It is a dylib
injected into an IPA — no jailbreak and no TrollStore required.

This rewrite targets iOS 14 and newer, including iOS 26/27.

## What it does

Immortalizer combines four independent mechanisms:

1. **Scene filtering** — keeps the app's in-process `UIScene` foreground by
   filtering the settings diff sent to `FBSWorkspaceScenesClient`. The check is
   typed (`BSSettings`), not string matching, with a string fallback when the
   private API changes shape.
2. **Lifecycle suppression** — hides resign-active/background notifications from
   the app, which stops iOS 26/27 apps from pausing themselves. On by default.
3. **Pause shield** — blocks automatic `AVPlayer`/`AVAudioPlayer` pauses during
   the background transition and blocks `AVAudioSession setActive:NO` while
   backgrounded.
4. **Keepalive** — a silent `AVAudioEngine` source node (or an opt-in PiP,
   location, or Bluetooth strategy) keeps the process eligible to run.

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

1. Build the dylib (see **Build**), or download the artifact from GitHub Actions.
2. Patch the IPA so the app declares the audio background mode:

   ```sh
   ./tools/patch-ipa.sh MyApp.ipa
   ```

   Optional fallbacks:

   ```sh
   ./tools/patch-ipa.sh MyApp.ipa --location --bluetooth
   # or
   ./tools/patch-ipa.sh MyApp.ipa --all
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
  `Picture in Picture`, `Location`, `Bluetooth`. A dimmed strategy can still be
  tapped; it explains what the IPA is missing.
- **Aggressive lifecycle suppression** — on by default. Turn it off if an app
  loses state when backgrounded.
- **Diagnostics** — hook status, environment, audio state, and a recent log.

### Strategies

| Strategy | Requirement | Notes |
|---|---|---|
| Auto | — | Picks the best available option |
| App audio | `audio` mode | The app already plays audio; no silent engine is added |
| Silent audio | `audio` mode | One `AVAudioEngine` with a zero-filled source node |
| Picture in Picture | `audio` mode, iOS 15+ | Visible PiP window; opt-in. Armed while foreground, starts when you leave the app |
| Location | `location` mode + Always usage string | Low-power updates; opt-in, battery cost |
| Bluetooth | `bluetooth-central` mode + usage string | Low-power scan; opt-in, battery cost |
| Background task | — | Time-limited fallback, not indefinite |

If a strategy cannot start, Immortalizer walks down the ladder automatically
and records the failure in the log and the `Last error` diagnostic row.

## Verify it works

1. Enable the orb, then press the Home button / swipe up.
2. Reopen the app after a minute and open **Diagnostics**.
3. Expected values:
   - `Audio mode: Declared`
   - `Silent engine: Running` (for Silent audio) or `Session active: Yes`
   - `Scene filtering: Installed`
   - `Physical background: Yes` while the app was backgrounded
4. Leave the app backgrounded for several minutes, then return. If the app was
   terminated, copy the diagnostics report and check the log for the last
   keepalive action before the gap.

## Diagnostics

Long-press the orb, open **Diagnostics**, then use **Copy** or **Share** before
filing an issue. The report includes iOS version, device, bundle ID, declared
background modes, hook status, audio session state, and the recent log.

If the report says `Audio mode: Missing`, patch the IPA with
`tools/patch-ipa.sh` and reinstall.

## Build

```sh
export THEOS=~/theos
make FINALPACKAGE=1 -j$(sysctl -n hw.ncpu)
```

The dylib is written to `.theos/obj/ZImmortalizerJailed.dylib`. The Makefile
uses the iOS 16.5 SDK with a deployment target of iOS 14.0 and an install name of
`@executable_path/Frameworks/ZImmortalizerJailed.dylib`, which is what jailed
injection expects.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `Audio mode: Missing` | Patch the IPA with `tools/patch-ipa.sh`, then re-sign. |
| App still suspends after a few minutes | Confirm `Silent engine: Running`; check for an audio interruption in the log. Some apps stop their own audio after the 5 s pause shield; try `Silent audio` instead of `App audio`. |
| App loses state when backgrounded | Turn off **Aggressive lifecycle suppression**. |
| Notifications do not appear while backgrounded | Ensure the app sets a `UNUserNotificationCenter` delegate and that Immortalizer is enabled. The hook is installed before launch. |
| PiP never appears | PiP needs iOS 15+, the `audio` background mode, and is armed while the app is in the foreground. Select **Picture in Picture**, then leave the app. Diagnostics should show `PiP possible: Yes` before you background. If it stays `No`, try another strategy. |
| Location/Bluetooth row is dimmed | The IPA does not declare the matching background mode or usage string. Re-patch with `--location` / `--bluetooth`. Location also needs an Always usage description. |
| Orb does not appear | The app may create its window late. Wait a few seconds, or reopen the app. Check the log for `orb attached to scene`. |

## Known limits

- Without a declared background mode, no keepalive can guarantee execution.
- Suppressing lifecycle notifications can cause apps that save state on
  background to lose state. Use the toggle if that happens.
- PiP is visible and can be closed by the user.
- Location and Bluetooth keepalives cost battery and require permission.
- Private APIs can change again. Every hook is guarded and logged, and the
  diagnostics report shows which hooks installed.

## License

GPL-3.0. See `LICENSE`.
