# DartBox

[![Lifetime downloads](https://img.shields.io/endpoint?url=https%3A%2F%2Fdartbrowser.com%2Fdartbox%2Fdownloads.json&logo=github&cacheSeconds=1800)](https://github.com/dartbrowser/dartbox/releases)

**Disposable computers for AI agents, on the Mac you already have.**

DartBox gives an AI agent a whole computer to work in, with full control of it, without
giving it yours. Each agent runs in its own virtual machine that starts clean, cannot see
your files, your clipboard or your devices, and is thrown away when the work is done.
There is no need for a separate Mac just for agents.

DartBox is made by [Dart Browser](https://dartbrowser.com/dartbox.html). It is built on
[UTM](https://github.com/utmapp/UTM) (QEMU and Apple Virtualization) and follows the
security model of [Dangerzone](https://dangerzone.rocks): treat what runs inside as
hostile, isolate it, and keep nothing it touched.

Install it with one command. GitHub Actions builds DartBox from this public source code and
attests every build, so you can check where your copy comes from; or build it yourself.

## What it does

- **Disposable by default.** Every run starts from the virtual machine as you set it up
  (the *template*) and discards everything the guest changed when it stops. QEMU guests
  use snapshot mode; Apple Virtualization guests use ephemeral overlays on macOS 27 and
  instant APFS clones of their disks on macOS 12 to 26. You update a template on purpose,
  with **Run and Save Changes**.
- **Isolated by default (Sandbox Mode).** No shared clipboard, no shared folders, no USB
  devices, no microphone. The guest is never bridged onto your network, custom QEMU
  arguments are refused, and the guest can be made fully offline. Each rule can be turned
  off in Settings, or locked by your administrator with a configuration profile.
- **Sessions for agents.** `dartctl session create` makes a disposable copy of a template
  (an instant APFS clone with its own MAC address), starts it, and gives it a time to
  live. Run commands as root in the guest, move files in and out, and destroy the session
  when the agent is done. Run as many side by side as your Mac can hold (Apple allows two
  macOS guests at a time).
- **Computer use.** `dartctl screenshot`, `dartctl input type` and `dartctl input click`
  let an agent that works from screenshots drive any guest with a desktop: macOS, Windows,
  or the desktop version of the Ubuntu template.
- **Kill switch.** *Stop All Virtual Machines* in the menu bar, or `dartctl panic`, stops
  every guest at once and destroys every session.
- **Any guest UTM runs.** Linux, Windows and macOS (on Apple silicon), virtualized at near
  native speed or emulated for other architectures.

## Quick start

1. **Install DartBox** (macOS 12 or newer, Apple silicon or Intel):

   ```sh
   curl -fsSL https://dartbrowser.com/dartbox/install.sh | bash
   ```

   The [installer](scripts/install.sh) downloads the latest release for your Mac, checks it,
   puts DartBox in Applications and `dartctl` on your PATH. Run it again to update. See
   [Installing DartBox](Documentation/Install.md), or [build it from source](Documentation/BuildFromSource.md)
   if you prefer.

2. **Get Ubuntu for your agents**:

   ```sh
   curl -fsSL https://dartbrowser.com/dartbox/ubuntu.sh | bash
   ```

   The [script](scripts/ubuntu-template.sh) downloads the newest Ubuntu LTS for your Mac's
   processor from Ubuntu's own servers, checks it, and makes the template *Ubuntu Agent*,
   which sets itself up in a few minutes. It has no desktop, since most agents work in a
   terminal; for agents that use the screen, add `-s -- --desktop` after `bash` to get the
   desktop version. See [Agent templates](Documentation/Templates.md), also for Windows and
   macOS guests.

3. **Give an agent a session**:

   ```sh
   SESSION=$(dartctl session create "Ubuntu Agent" --ttl 120)
   dartctl session wait "$SESSION"
   dartctl file push "$SESSION" /home/agent/task.md < task.md
   dartctl exec "$SESSION" --cmd /usr/bin/sudo -u agent -i my-agent --task task.md
   dartctl file pull "$SESSION" /home/agent/report.md > report.md
   dartctl session destroy "$SESSION"
   ```

   See [Running AI agents](Documentation/Agents.md) for the whole workflow, offline
   sessions, computer use and cleanup.

## Dangerzone and DartBox

| Dangerzone | DartBox |
| --- | --- |
| Opens a dangerous document in a sandbox | Runs an untrusted agent in a sandbox |
| gVisor inside a container, no network | A hardware virtual machine, offline or behind NAT and never bridged |
| A fresh container for every document, removed afterwards | A disposable run or session for every task, discarded afterwards |
| Only pixels come out of the sandbox | Only what you pull out with `dartctl` comes out: no clipboard, folders or devices are shared |
| Container image built from public sources and signed | DartBox and its dependencies built from public sources by GitHub Actions, with checksums and build attestations, or built on your Mac |

DartBox uses no Dangerzone code. Read the [security model](Documentation/SecurityModel.md)
for what DartBox protects against and what it does not.

## Documentation

- [Installing DartBox](Documentation/Install.md)
- [Building from source](Documentation/BuildFromSource.md)
- [Agent templates](Documentation/Templates.md)
- [Running AI agents](Documentation/Agents.md)
- [Security model](Documentation/SecurityModel.md)
- [How DartBox differs from UTM](Documentation/DartBox.md)
- UTM's [guides to installing guests](https://docs.getutm.app/) apply to DartBox too.

## License

DartBox is distributed under the [Apache License 2.0](LICENSE), like UTM. It is based on
UTM, copyright © osy and the UTM contributors; see [NOTICE](NOTICE). The dependencies
built by `scripts/build_dependencies.sh`, such as QEMU (GPL-2.0), keep their own licenses;
the [DartBox terms](https://dartbrowser.com/dartbox-terms.html) explain how to get their
source code for a release.

DartBox collects nothing about you: see the [DartBox privacy notice](https://dartbrowser.com/dartbox-privacy.html).

DartBox is not affiliated with or endorsed by the UTM project or by the Freedom of the
Press Foundation, which makes Dangerzone. UTM and Dangerzone are trademarks of their
respective owners.

Report security problems privately, as described in [SECURITY.md](SECURITY.md).
