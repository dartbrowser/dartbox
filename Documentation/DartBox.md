# How DartBox differs from UTM

DartBox is a fork of [UTM](https://github.com/utmapp/UTM) 5.0.9 (commit `3d4b8d8`) by
Dart Browser. This page is for maintainers: what changed, where, and how to bring in new
versions of UTM.

## Added

- **Sandbox Mode** (`Services/DartBox.swift`): `DartSandboxPolicy` is read from user defaults
  when a virtual machine starts. Both backends apply it: `UTMQemuVirtualMachine` and the
  QEMU argument builder, `UTMAppleVirtualMachine` and `UTMAppleConfiguration`. The QEMU
  backend keeps the policy of a run in `UTMQemuConfigurationQEMU.sandboxPolicy`, the Apple
  backend in `UTMAppleVirtualMachine.sandboxPolicy`, so the display windows can follow it.
- **Persistent runs** (`UTMVirtualMachineStartOptions.bootPersistent`): the explicit way to
  keep changes when runs are disposable: *Run and Save Changes*, `dartctl start --persistent`,
  or `saving true` in AppleScript.
- **Disposable Apple virtual machines before macOS 27**: `DartDisposableStorage` makes APFS
  clones of the writable disks into the run's disposable directory, and the firmware
  variable stores are copied as on macOS 27.
- **Settings → Sandbox** (`Platform/macOS/DartSandboxSettingsView.swift`).
- **Stop All Virtual Machines** in the menu bar.
- **dartctl** (`utmctl/DartCtlSessions.swift`): `session`, `screenshot`, `input` and `panic`.
- **Installing and building**: the one-command installer `scripts/install.sh`, releases
  published by the Build workflow, `scripts/build_from_source.sh`, `scripts/sign_mac.sh`,
  `scripts/dependencies_key.sh`, and the Dependencies workflow.
- **Agent templates**: `scripts/ubuntu-template.sh`, which makes an Ubuntu template from the newest
  Ubuntu cloud image in one command, `templates/`, and `scripts/launchd/` for session cleanup.

## Changed

- Product name, icons, strings and translations; see [Identity](#identity).
- `utmctl` is installed as `dartctl`, and `start` is disposable unless `--persistent` is given.
- New QEMU virtual machines use the emulated VLAN, and a Shared Network device of an older
  virtual machine runs as one, because DartBox has no vmnet entitlement.
- Clones get new MAC addresses by default, so sessions of one template can run side by side.
- Release notes come from this repository's releases.
- `.utm` bundles keep UTM's format and type (`com.utmapp.utm`), which DartBox imports instead
  of exporting, so DartBox and UTM open each other's virtual machines.

## Removed

- The remote server: its window and settings, and `UTMRemoteServer.start()` returns at once.
- Entitlements for USB devices, vmnet and bridged networking, the microphone, and the app's
  network server. Builds need no provisioning profile.
- DMG packaging and notarization, the UTM Gallery link, UTM's issue bot, funding links and
  translated READMEs.

The iOS, visionOS, UTM SE and UTM Remote targets are still in the project, untouched apart
from the shared code and identifiers, but DartBox does not build, test or support them.

## Identity

| What | Value | Where |
| --- | --- | --- |
| Product name | DartBox | `DartBox.productName`, `PRODUCT_NAME` of the macOS target, `InfoPlist.strings` |
| Bundle identifier prefix | `com.dartbrowser.dartbox` | `PRODUCT_BUNDLE_PREFIX` default in the project, plists and entitlements; scripts |
| App | `com.dartbrowser.dartbox.DartBox` | |
| App group | `TEAMID.com.dartbrowser.dartbox.DartBox` | entitlements, `sign_mac.sh` |
| Command line tool | `dartctl` | `PRODUCT_NAME` of the `utmctl` target, `UTMCtl.configuration` |
| Scripting access group | `com.dartbrowser.dartbox.vm-access` | `UTM.sdef`, `utmctl*.entitlements` |
| URL scheme | `dartbox://` | `Info.plist`, `DartBox.urlScheme` |
| Links | GitHub and dartbrowser.com | `DartBox` enum |

The Xcode project, its targets, the Swift module (`PRODUCT_MODULE_NAME = UTM`) and most type
names keep UTM's names, so that merges from UTM stay simple.

To rename the product again, change the table above, `productName` strings in the
`.lproj` folders (`CFBundleName`, window titles), the icons in `Platform/AppIcon.icon` and
`Platform/Assets.xcassets`, and the documentation.

## Conventions

- Put new DartBox code in `Dart*` files where possible, and mark each change to an UTM file
  with a `DartBox:` comment.
- Files from UTM that DartBox modifies carry `Modified by Dart Browser for DartBox` under
  their copyright line, as the Apache License requires.
- A new feature must not weaken Sandbox Mode when Sandbox Mode is on.

## Merging a new version of UTM

```sh
git remote add upstream https://github.com/utmapp/UTM.git   # once
git fetch upstream
git merge upstream/main          # or a release tag, such as v5.1.0
```

Conflicts usually come from strings that DartBox renamed and from `project.pbxproj`. Then:

1. Rebrand any new user-visible "UTM" strings, in the code and in the `.lproj` tables.
2. Check new features against Sandbox Mode: anything that shares host resources with the
   guest needs a rule.
3. Check new entitlements: DartBox must not need a provisioning profile.
4. Run `sh Tests/Static/run_all.sh`, build with `./scripts/build_from_source.sh`, and run
   `./scripts/test_utm.sh`.
5. If `scripts/build_dependencies.sh` or `patches/` changed, the Dependencies workflow
   publishes new dependencies when the merge reaches `main`.
