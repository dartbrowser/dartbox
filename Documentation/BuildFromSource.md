# Building DartBox from source

Most people should [install DartBox with one command](Install.md) instead: the installer
downloads DartBox as GitHub Actions built it from this source.

Build it yourself to check exactly what you run, to change it, or to sign it with your own
certificate. It takes a few minutes with prebuilt dependencies, and you don't need an Apple
Developer account.

## Requirements

- A Mac with Apple silicon or an Intel processor, running a macOS version that Xcode 27
  supports.
- **Xcode 27 or newer** from the App Store or [developer.apple.com](https://developer.apple.com/xcode/).
  DartBox uses the macOS 27 SDK. The command line tools alone are not enough.
- Several gigabytes of free disk space for the build, and tens of gigabytes more if you
  build the dependencies yourself.
- [Homebrew](https://brew.sh), only if you build the dependencies yourself.

The DartBox app runs on macOS 12 or newer, like UTM. Some features need a newer macOS,
for example the ephemeral disk overlays of macOS 27.

## 1. Set up Xcode

Install Xcode, open it once to install its components, then select it and accept its license:

```sh
sudo xcode-select -s /Applications/Xcode.app
sudo xcodebuild -license accept
```

## 2. Get the source

```sh
git clone https://github.com/dartbrowser/dartbox.git
cd dartbox
```

To build a release rather than the latest development version, check out its tag, for
example `git checkout v1.0.0`.

## 3. Build

```sh
./scripts/build_from_source.sh
```

The script:

1. checks that a suitable Xcode is selected;
2. gets the dependencies (QEMU, SPICE and the libraries they need) for your Mac's
   architecture, see [Dependencies](#dependencies) below;
3. builds DartBox with `xcodebuild`;
4. signs it for your Mac with an ad-hoc signature, and writes it to `build/DartBox.app`.

Add `--install` to copy it to `/Applications` when it is done. Run
`./scripts/build_from_source.sh --help` for every option.

## 4. Run

Open `DartBox.app`. Then put the command line tool on your `PATH`, so you and your agents
can run `dartctl`:

```sh
sudo mkdir -p /usr/local/bin
sudo ln -sf /Applications/DartBox.app/Contents/MacOS/dartctl /usr/local/bin/dartctl
dartctl --help
```

`dartctl` talks to the app with Apple events, so the first time it runs, macOS asks you to
allow your terminal to control DartBox. It does not work from an SSH session or before you
log in.

Next, [make an agent template](Templates.md) and [run an agent](Agents.md).

## Dependencies

DartBox links QEMU and about thirty other open source libraries, which are built by
`scripts/build_dependencies.sh` into a `sysroot-macOS-<architecture>` folder at the root of
the source tree. The build script gets them in one of three ways, chosen with `--deps`:

| `--deps` | What it does | Time |
| --- | --- | --- |
| `download` (default) | Downloads the dependencies that DartBox's CI built from this exact source tree | Minutes |
| `build` | Builds every dependency from source on your Mac | An hour or more |
| `auto` | Downloads them, or builds them if none are published for this source tree | |

### Prebuilt dependencies

The [Dependencies workflow](../.github/workflows/dependencies.yml) builds the dependencies
from their public sources on GitHub Actions and publishes them as a release named
`deps-<key>`, where the key is a hash of `scripts/build_dependencies.sh`,
`scripts/fixup.sh` and `patches/`. `./scripts/dependencies_key.sh` prints the key of your
source tree, so a download always matches the sources you build.

Every download is checked against its SHA-256 checksum. If the [GitHub CLI](https://cli.github.com)
is installed and logged in, the script also verifies the build provenance attestation,
which proves that the archive was built by this repository's workflow. You can check it by hand:

```sh
gh attestation verify sysroot-macOS-arm64.tgz --repo dartbrowser/dartbox
```

To use another fork's releases, set `DARTBOX_DEPS_REPOSITORY=owner/repo`.

### Building the dependencies yourself

```sh
./scripts/build_from_source.sh --deps build --tools
```

`--tools` installs the build tools with Homebrew and pip. To install them yourself instead:

```sh
brew install bison pkg-config gettext glib-utils libgpg-error nasm make \
  meson cmake llvm spirv-llvm-translator spirv-tools libxcb libxrandr
python3 -m pip install --user six pyparsing pyyaml setuptools distlib mako
```

Some Homebrew packages, such as `libusb` and `gawk`, are known to break the build of the
dependencies. If it fails, build in a fresh macOS user account or virtual machine, or use
the prebuilt dependencies.

## Signing with your own certificate

The ad-hoc signature runs DartBox on the Mac that built it, with every feature. To sign
with your own certificate instead, for example to copy the app to your other Macs:

```sh
./scripts/build_from_source.sh --team ABCDE12345 --identity "Apple Development: you@example.com"
```

The team is your Apple Developer team ID. DartBox does not use Apple's restricted
virtualization entitlements, so no provisioning profile is needed.

## Updating

```sh
git pull
./scripts/build_from_source.sh --install
```

When the dependency sources change, the key changes and the script gets the new
dependencies. Delete old `sysroot-*` folders to reclaim the space.

## Developing in Xcode

Once the dependencies are in place, open `UTM.xcodeproj` and run the `macOS` scheme. The
project, its targets and the Swift module keep UTM's names so that changes from UTM merge
cleanly; the app they build is DartBox. See [macOS development](MacDevelopment.md).

## Testing

```sh
sh Tests/Static/run_all.sh     # static checks, also on Linux with --no-sdp
./scripts/test_utm.sh          # unit tests, hosted by a test build of DartBox
./scripts/test_utm.sh -v       # also start real virtual machines
```

## Troubleshooting

- **"Xcode is not selected"**: run `sudo xcode-select -s /Applications/Xcode.app`.
- **"No prebuilt dependencies are published for this source tree"**: your source tree has
  dependency changes that CI has not built yet. Use `--deps build`.
- **"dartctl does not work from SSH sessions"**: Apple events need a logged-in desktop
  session. Run `dartctl` from Terminal on the Mac.
- **The app does not open**: remove the quarantine attribute that some download tools add,
  with `xattr -dr com.apple.quarantine /Applications/DartBox.app`.
