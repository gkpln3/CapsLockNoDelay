# CapsLockNoDelay

Make short Caps Lock taps register on macOS. This source version adds a **⇪** menu bar item and starts **disabled** on first use. [Published builds](https://github.com/gkpln3/CapsLockNoDelay/releases) may behave differently.

## Build and install

Use a recent macOS SDK (13 or later), Swift and the Apple Command Line Tools or Xcode. The app retains the 10.15 deployment target; building requires newer tools, including `plutil -extract … raw`.

From the repository root, as your normal user:

```sh
./Tests/run.sh        # hardware-free checks
./install.sh --check  # build and verify without installing
./install.sh          # install in ~/Applications, without launching
```

The script builds an optimized Release for the current architecture with `swiftc`, packages the icon and project metadata, and signs locally with the app's sandbox entitlements. It checks the signature, compares the staged copy to the build, then moves it into place without replacing existing files. It never edits `/Applications`, grants permissions or configures login items. To upgrade, quit the old user copy and move it somewhere safe first. Keep it for rollback.

The [Homebrew cask](https://formulae.brew.sh/cask/capslocknodelay) is disabled (`fails_gatekeeper_check`). A local ad hoc signature checks integrity, **not** developer identity or notarization. Don't disable Gatekeeper. For distribution, use Developer ID signing with the hardened runtime, [notarize the distribution](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution) and staple the ticket. Check the delivered app with `codesign --verify --strict --verbose=2`, `xcrun stapler validate` and `spctl --assess --type execute --verbose=4`, each followed by its path. These distribution checks are separate from the local build.

## Use the ⇪ menu

Quit any other copy first (use Activity Monitor for older background-only builds). Open `~/Applications/CapsLockNoDelay.app` in Finder, choose a mode and click **Enable**. **Disable** stops handling taps without quitting. **Launch at Login** is a separate opt-in on macOS 13 and later; approve it under General → Login Items if asked. On older systems use Users & Groups → Login Items.

If macOS already uses Caps Lock to switch input sources, the app stays inactive to avoid switching twice. To let the app handle taps, turn that option off yourself in System Settings → Keyboard → Input Sources (Text Input → Edit on some versions). An unset `TISRomanSwitchState` uses normal Caps Lock behavior; an unexpected value pauses the app. The app doesn't edit your keyboard preferences or input source list.

| Mode | What happens |
| --- | --- |
| Automatic | Tries the built-in `CapsLockDelayOverride` first. If the value reads back as zero, no key monitor or permission is needed. This confirms the setting, **not** the behavior of a specific keyboard. If taps still fail, choose Compatibility. |
| Compatibility | Watches only Caps Lock edges. On release before 180 ms, it checks the lock state and only toggles if it hasn't already changed. Holds are left to macOS. |
| Language: ไทย ↔ English | Add Thai and English input sources yourself and select one of them. A short tap selects an enabled source in the other language. A change during the press is left alone. If several layouts match, the first available match is used. |

Only Compatibility, Language and Automatic's fallback need **Input Monitoring**. Choose **Allow Input Monitoring…** or go to System Settings → Privacy & Security → Input Monitoring, then **Retry**. On older systems look under Security & Privacy → Privacy. Reopen the app if macOS requires it. No Accessibility permission is requested. **Diagnostics** shows mode, status and switching settings, not keystrokes or typed text.

## Recovery and rollback

- Automatic reads `hidutil property --get CapsLockDelayOverride`. It tries zero only for an unset or default (`-1`) value, preserves pre-existing overrides and falls back if the setting is unavailable or ineffective. If a write cannot be verified, it pauses rather than starting a second handler. Use **Retry** after correcting the problem.
- The override affects the system, not one keyboard. On disable, mode change or normal quit the app tries to reset its own zero to the default (`-1`), not overwrite a different value. A crash may leave the override set; an identical zero written by another tool cannot be distinguished. Check the value first. If you know the previous setting was the default, the manual reset is `hidutil property --set '{"CapsLockDelayOverride":-1}'`. Support and persistence vary by macOS version.
- The app rechecks settings and monitoring access periodically and after wake. Device changes clear unfinished presses. If a keyboard misses taps after reconnecting, choose **Retry**. Hardware, sandbox restrictions, remappers and the timing of macOS changes can affect results. Monitoring does not suppress native events; a language tap may also change Caps Lock. Avoid pressing Caps Lock on multiple keyboards at once.
- To uninstall, turn off Launch at Login, disable and quit the app, then move the user copy to the Trash. Restore your saved copy if needed. Remove any unwanted permission in System Settings.

## Verify a change

`./Tests/run.sh` exercises state transitions with simulated hardware, input sources and settings, plus installer refusal cases in a temporary home. It does not launch the app. Before releasing, check the following on a Mac:

1. With built-in and external keyboards, try short taps, rapid taps and holds from both lock states. Check the LED and typed case. Repeat after sleep and reconnect.
2. Test Automatic with and without an existing override. Confirm the setting after disabling and quitting. Try Compatibility if readback succeeds but taps still fail.
3. Deny, grant and revoke Input Monitoring; try **Retry**. Check that disabling stops handling taps. Test opt-in login, approval and removal.
4. With Thai and English enabled, check one switch per tap in both directions. Remove one source, restore it and retry. Turn on macOS Caps Lock switching and confirm the app yields to the system.
