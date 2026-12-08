# Installing DartBox

One command installs DartBox, or updates it:

```sh
curl -fsSL https://dartbrowser.com/dartbox/install.sh | bash
```

It takes about a minute. You need a Mac with Apple silicon or an Intel processor, running
macOS 12 or newer. Some features need a newer macOS: see [How DartBox differs from UTM](DartBox.md).

## What the installer does

The installer is [scripts/install.sh](../scripts/install.sh), served from dartbrowser.com.
Read it before you run it if you like; it is short. It:

1. Finds the latest release of [github.com/dartbrowser/dartbox](https://github.com/dartbrowser/dartbox/releases),
   or the one you ask for with `--version`.
2. Downloads `DartBox-macos-arm64.zip` (Apple silicon) or `DartBox-macos-x86_64.zip` (Intel)
   and the release's `SHA256SUMS`.
3. Checks the SHA-256 checksum of the download. When the [GitHub CLI](https://cli.github.com)
   is installed and signed in, it also checks GitHub's build attestation, which proves that
   GitHub Actions built the file from this repository.
4. Checks the code signature of DartBox.app, then puts it in `/Applications`, replacing an
   older copy.
5. Links `dartctl` in `/usr/local/bin`, asking for your password if that folder needs it.
   A `dartctl` that is not DartBox's is left alone.

It changes nothing else: no launch agents, no background services, no changes to your shell
profile.

Every release is built by the [Build workflow](../.github/workflows/build.yml) from the public
source, as described in the [release guide](Release.md).

## Next: Ubuntu for your agents

A second command gives DartBox a template to make agent sessions from. It downloads the
newest Ubuntu LTS for your Mac's processor straight from Ubuntu's servers and sets it up in a
few minutes:

```sh
curl -fsSL https://dartbrowser.com/dartbox/ubuntu.sh | bash
```

The template has no desktop, since most agents work in a terminal; agents that use the screen
get the desktop version with `bash -s -- --desktop`. See [Agent templates](Templates.md) for
what it does, its other options and other guests, then [Running AI agents](Agents.md).

## Options

Put options after `bash -s --`:

```sh
curl -fsSL https://dartbrowser.com/dartbox/install.sh | bash -s -- --version 0.1.0
```

| Option | What it does |
| --- | --- |
| `--version X.Y.Z` | Install that release instead of the latest one. |
| `--dir DIR` | Install DartBox.app in `DIR` instead of `/Applications`, for example `~/Applications`. |
| `--bin-dir DIR` | Link `dartctl` in `DIR` instead of `/usr/local/bin`, for example `~/.local/bin`. |
| `--no-dartctl` | Do not link `dartctl`. It is always at `DartBox.app/Contents/MacOS/dartctl`. |
| `--uninstall` | Remove DartBox and the `dartctl` link. Your virtual machines are kept. |

Without an administrator account, install in your home folder:
`... | bash -s -- --dir ~/Applications --bin-dir ~/.local/bin`.

## Updating

DartBox does not update itself. Quit it, then run the install command again. After an update,
DartBox shows what is new the first time it starts.

## Uninstalling

```sh
curl -fsSL https://dartbrowser.com/dartbox/install.sh | bash -s -- --uninstall
```

This removes DartBox.app and the `dartctl` link. Your virtual machines and settings stay in
`~/Library/Containers/com.dartbrowser.dartbox.DartBox` (unless you saved virtual machines
elsewhere); delete that folder to remove them too.

## Checking a release yourself

```sh
gh release download --repo dartbrowser/dartbox --pattern 'DartBox-macos-*.zip' --pattern SHA256SUMS
shasum -a 256 -c SHA256SUMS
gh attestation verify DartBox-macos-arm64.zip --repo dartbrowser/dartbox
```

The attestation names the commit and the workflow run that built the file, so you can read
exactly what went into it.

## Signing and Gatekeeper

Releases are signed ad hoc, not with an Apple Developer ID, and are not notarized by Apple.
DartBox does not use Apple's restricted entitlements, so every feature works without them.
`curl` does not mark what it downloads as quarantined, so macOS opens DartBox installed by the
installer without a warning. If you download a release with a web browser instead, macOS
refuses to open it: use the installer, or [build DartBox yourself](BuildFromSource.md).

## Troubleshooting

* **"No DartBox release is published yet"**: the first release is still being built. Try again
  later, or [build from source](BuildFromSource.md).
* **"DartBox is running"**: stop your virtual machines, quit DartBox (also from the menu bar
  icon, if it is shown), and run the installer again.
* **"/usr/local/bin is not on your PATH"**: add it to `PATH` in your shell profile, or run
  `/Applications/DartBox.app/Contents/MacOS/dartctl` by its full path.
* **The download fails behind a proxy or firewall**: the installer needs to reach `github.com`
  and `objects.githubusercontent.com` over HTTPS. `curl` uses the proxy in `HTTPS_PROXY`.

## Privacy and terms

DartBox has no account, no analytics and no telemetry. The installer contacts dartbrowser.com
and GitHub, which see your IP address like any website. See the
[DartBox privacy notice](https://dartbrowser.com/dartbox-privacy.html) and the
[DartBox terms](https://dartbrowser.com/dartbox-terms.html).
