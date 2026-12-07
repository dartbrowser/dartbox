# macOS development

DartBox is a sandboxed Mac app built from UTM's Xcode project. To build it once, follow
[Building from source](BuildFromSource.md). This page covers working on the code.

## Dependencies

Get the dependencies for your architecture with `./scripts/build_from_source.sh`, which puts
them in `sysroot-macOS-arm64` or `sysroot-macOS-x86_64` at the root of the source tree, or
build them directly:

```sh
./scripts/build_dependencies.sh -p macos -a arm64
```

For universal binaries, build both architectures and combine them:

```sh
./scripts/pack_dependencies.sh . macos arm64 x86_64
```

If you are developing QEMU, pass `-q PATH_TO_QEMU_SOURCE` to `build_dependencies.sh`; it must
be a UTM compatible fork of QEMU.

## Building

```sh
./scripts/build_utm.sh -k macosx -s macOS -a arm64 -o build/DartBox
./scripts/sign_mac.sh build/DartBox.xcarchive build
```

`build_utm.sh` writes an archive, `build/DartBox.xcarchive`, and `sign_mac.sh` signs the app
in it for your Mac as `build/DartBox.app`. Add `-a "arm64 x86_64"` for a universal build.

## Xcode

Open `UTM.xcodeproj` and run the `macOS` scheme. Xcode signs with the unsigned entitlement
files (`*-unsigned.entitlements`) unless a `CodeSigning.xcconfig` sets
`DEVELOPER_ACCOUNT_VM_ACCESS = YES`; see `CodeSigning.xcconfig.sample`. Both sets work for
DartBox, which uses no restricted entitlements.

Due to a macOS bug, the app may crash when a virtual machine starts with the debugger
attached. Start DartBox without the debugger, start a virtual machine, then attach with
Debug → Attach to Process; later virtual machines start normally.

## Tests

```sh
sh Tests/Static/run_all.sh    # static checks
./scripts/test_utm.sh         # unit tests
./scripts/test_utm.sh -v      # with tests that start virtual machines
```
