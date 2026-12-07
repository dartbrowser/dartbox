# DartBox: notes for coding agents

DartBox is Dart Browser's edition of UTM: a macOS app that runs AI agents in disposable,
isolated virtual machines. It is a fork of UTM that keeps UTM's project structure, so read
[Documentation/DartBox.md](Documentation/DartBox.md) for what differs and where, and
[Documentation/SecurityModel.md](Documentation/SecurityModel.md) for what must not break.

## Building

DartBox **cannot** build without prebuilt native dependencies (QEMU, SPICE, …) in a
`sysroot-macOS-<arch>` directory at the repo root. `./scripts/build_from_source.sh`
downloads them (or builds them with `--deps build`, which is slow), builds the app and signs
it ad-hoc; see [Documentation/BuildFromSource.md](Documentation/BuildFromSource.md).
Building needs macOS and Xcode 27. On Linux, only the static checks run:
`sh Tests/Static/run_all.sh --no-sdp`.

Only the macOS app (`macOS` scheme) and `dartctl` (`utmctl` target) are built and supported;
the iOS, visionOS, UTM SE and UTM Remote targets are inherited from UTM and unmaintained.

## Architecture

Layered: platform-independent backend (`Services/`, `Configuration/`) + SwiftUI frontend
(`Platform/`). See [Documentation/Architecture.md](Documentation/Architecture.md). Load-bearing
facts:

- **Two VM backends** behind the `UTMVirtualMachine` protocol: `UTMQemuVirtualMachine` (QEMU,
  via QEMUKit/CocoaSpice) and `UTMAppleVirtualMachine` (Virtualization.framework).
- **Sandbox Mode** (`Services/DartBox.swift`): `DartSandboxPolicy` is read when a VM starts
  and applied by both backends, the QEMU argument builder and the Apple configuration
  builder. Every way to start a VM goes through the backends' `start`, so new start paths
  are covered; new ways to share host resources with a guest are not, and need a rule.
- **Config is the serialization format**: parallel `Codable` trees `UTMQemuConfiguration`
  and `UTMAppleConfiguration` (a plist in the `.utm` bundle). Runtime-only state, such as
  `isDisposable` and `sandboxPolicy` of `UTMQemuConfigurationQEMU`, is not saved.
- **QEMU runs out of process** in a sandboxed XPC helper (`QEMUHelper` → `QEMULauncher`);
  host files reach it only through security-scoped bookmarks.
- **dartctl** (`utmctl/`) is a sandboxed client of the AppleScript interface (`Scripting/`).
  Records passed to the app are keyed by sdef property names.

## Generated files: never hand-edit

Edit the generator and regenerate: `Configuration/QEMUConstantGenerated.swift`
(`scripts/const-gen.py`), `Scripting/UTMScripting.swift` (`scripts/bridge-gen.sh` from
`UTM.sdef`; `Tests/Static/check_scripting_bridge.py` keeps them in step), and the QAPI/QMP
wrappers (produced by the dependency build). Third-party patches live in `patches/`.

## Conventions

- Follow [CONTRIBUTING.md](CONTRIBUTING.md) for style, concurrency and design.
- Keep DartBox code in `Dart*` files where possible; mark each change to a file from UTM with
  a `DartBox:` comment, and keep the `Modified by Dart Browser for DartBox` line under the
  copyright notice of every UTM file you change.
- Never weaken a Sandbox Mode rule, and add no entitlement that needs a provisioning profile.
- Keep `.lproj` translations in step when you change a user-visible string: the English
  text is the key.
- Commit titles are `component: short description`, with the reasoning in the body. Name
  the AI tool and model in a trailer of every commit it helped with.
- Run `sh Tests/Static/run_all.sh` before committing.
