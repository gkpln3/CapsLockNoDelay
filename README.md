# CapsLockNoDelay

Switch between Thai and English on the **first Caps Lock key-down** on macOS. Holding the key sends just one request. Release only rearms that keyboard. There is no tap duration or delay to configure. [Published builds](https://github.com/gkpln3/CapsLockNoDelay/releases) may behave differently.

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

## Set up switching

1. Quit any other copy. In **System Settings → Keyboard → Text Input → Edit** (Input Sources on older versions), add a Thai keyboard layout and an English one, such as Thai and ABC. Select either layout.
2. Turn **off** the macOS option to use Caps Lock to switch input sources. Otherwise two handlers could switch back and forth. If the app cannot verify that this option is off, it stays paused.
3. Open `~/Applications/CapsLockNoDelay.app` in Finder. **Opening the app starts switching as soon as setup is complete.** Previous mode and on/off preferences are ignored. If you have a login item for this app, the same behavior applies at login.
4. If the ⇪ menu says **Allow Input Monitoring…**, select that status and allow this copy in **Privacy & Security → Input Monitoring** (Security & Privacy → Privacy on older versions). Reopen the app if macOS requires it. Accessibility access is not required.

The ⇪ menu shows the current status and **Quit CapsLockNoDelay**. **Ready** means the listener has a keyboard and a supported layout, not that a physical press was tested. The app rechecks setup every five seconds, reconnects after wake and tracks each keyboard independently. If a switch is not confirmed, check the selected layout and press again. No second request is made for that press.

## Behavior and limits

- The app reads the current source on each press. It chooses the first enabled, selectable keyboard layout for the opposite primary language. Other languages and input methods are left alone. The app refreshes its layout list when macOS reports a change to enabled sources.
- The listener filters for Caps Lock only. It does not log typing, block events, rewrite keys, change the Caps Lock state or edit system preferences. **macOS may still toggle capitalization and the LED, especially on a hold.** If that happens, try **Keyboard → Keyboard Shortcuts → Modifier Keys → Caps Lock → No Action** for that keyboard. Test again: on some setups the remap may also stop detection. Restore the original mapping if it does; to avoid the side effect, quit the app and use the macOS input-source shortcut instead.
- The request runs as soon as the app receives the down event. The OS or foreground app can still process the next character before the new layout takes effect. A delayed, missed or reordered hardware event is not something the app can replay.
- To stop switching, quit the app. To uninstall, move the user copy to the Trash. Restore your saved copy if needed. Remove any old login entry or monitoring permission yourself in System Settings.

## Verify a change

`./Tests/run.sh` exercises press ordering and recovery with simulated keyboards, layouts and settings, plus installer refusal cases in a temporary home. It does not launch the app, type characters or measure OS latency.

For a physical A/B check, run the previous language build and this build **one at a time**, with the same keyboard, layouts and blank TextEdit document. From each starting language, press Caps Lock and immediately type the same letter before releasing Caps Lock. Compare the first character and input indicator over several trials. Repeat with rapid taps and a long hold; check for exactly one change per press, capitalization and LED changes. Repeat after sleep and keyboard reconnect. Separately check quitting and reopening, denied access, a missing layout and macOS switching enabled.
