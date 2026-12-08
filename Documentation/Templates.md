# Agent templates

A template is an ordinary DartBox virtual machine that you set up once, with the operating
system and the tools your agents need. Agents never run in the template itself: each one
gets a disposable [session](Agents.md), a copy of the template that is thrown away after use.

In Sandbox Mode a plain **Run** is disposable, so nothing you do in it is kept. To install or
update a template, start it with **Run and Save Changes** (in the virtual machine's context
menu), or from Terminal:

```sh
dartctl start "Ubuntu Agent" --persistent
```

## Ubuntu in one command

```sh
curl -fsSL https://dartbrowser.com/dartbox/ubuntu.sh | bash
```

[`ubuntu-template.sh`](../scripts/ubuntu-template.sh) makes the template *Ubuntu Agent*:

1. It asks Ubuntu which release is the newest LTS, and downloads Ubuntu's official cloud
   image for your Mac's processor, ARM64 on Apple silicon or AMD64 on Intel, from
   [cloud-images.ubuntu.com](https://cloud-images.ubuntu.com/). It checks the download
   against the `SHA256SUMS` Ubuntu publishes next to it. Nothing comes from anywhere else.
2. It imports the image into DartBox with a 64 GB disk (only what Ubuntu uses takes space on
   your Mac), 4 GB of memory and 4 cores, and a small setup disk for cloud-init.
3. The template starts once, keeping its changes. Ubuntu updates itself and runs
   [`prepare-template.sh`](../templates/ubuntu/prepare-template.sh), which installs the QEMU
   guest agent and common tools and creates the `agent` account, then switches itself off.
   This takes about 5 to 10 minutes; you can watch it in the template's window.
4. A disposable session checks that the template works, and is destroyed.

macOS asks once whether Terminal may control DartBox: allow it.

The template has no desktop: most agents work in a terminal, and sessions start faster and
use less memory without one. For agents that use the screen, make the desktop version, which
adds Ubuntu's desktop and logs the agent in to it:

```sh
curl -fsSL https://dartbrowser.com/dartbox/ubuntu.sh | bash -s -- --desktop
```

Options go after `bash -s --`, like `--desktop` above:

| Option | What it does |
| --- | --- |
| `--desktop` | The desktop version, for agents that use the screen: also install Ubuntu's desktop and log the agent in to it. Takes about 20 minutes |
| `--release latest` | The newest Ubuntu release, LTS or not. Or a version, such as `--release 24.04` |
| `--name NAME` | Another name than *Ubuntu Agent* |
| `--memory MIB`, `--cpus N`, `--disk GIB` | Size of the template and its sessions: 4096, 4 and 64 by default |

Run it again when a newer Ubuntu comes out, with another `--name` or after deleting the old
template.

## Add your agent's tools

Start the template keeping its changes, install what your agent needs, and shut it down
cleanly:

```sh
dartctl start "Ubuntu Agent" --persistent
dartctl session wait "Ubuntu Agent"
dartctl exec "Ubuntu Agent" --cmd /usr/bin/sudo -u agent -i bash -c 'npm install --global my-agent'
dartctl stop "Ubuntu Agent" --request
```

Log in to nothing and store no secrets in a template: see [Secrets](Agents.md#secrets).
Sessions created afterwards start from the new version.

## Which kind of template

| Guest | Backend | How agents use it |
| --- | --- | --- |
| Linux (recommended) | QEMU, *Virtualize* | `dartctl exec`, `file push`/`pull` and `session wait`, through the QEMU guest agent; or the screen |
| Windows | QEMU, *Virtualize* on Intel or *Emulate* | Same as Linux once the guest agent is installed |
| macOS (Apple silicon) | Apple Virtualization | SSH, or the screen (`screenshot` and `input`). There is no guest agent. Apple allows two macOS guests at a time |

The commands that run in the guest need the QEMU guest agent, which only the QEMU backend
provides. When you create a Linux virtual machine, leave *Use Apple Virtualization* off.

## Ubuntu template by hand

The steps the one command takes for you, with Ubuntu's server installer instead of its cloud
image.

1. Download [Ubuntu Server](https://ubuntu.com/download/server) for your Mac: ARM64 on Apple
   silicon, AMD64 on Intel.
2. In DartBox choose **Create a New Virtual Machine** → **Virtualize** → **Linux**, select
   the ISO, and give it at least 4 GB of memory, 4 cores and a 32 GB disk. Name it
   `Ubuntu Agent`.
3. Start it with **Run and Save Changes** and install Ubuntu. When the installer finishes,
   shut down, clear the ISO from the virtual machine's CD/DVD drive, and start it again with
   **Run and Save Changes**.
4. In the guest, install the guest agent so DartBox can reach it:

   ```sh
   sudo apt-get update && sudo apt-get install -y qemu-guest-agent
   sudo systemctl start qemu-guest-agent
   ```

5. From Terminal on your Mac, copy the preparation script into the guest and run it. It
   installs common tools, creates the `agent` account (with passwordless `sudo`, since the
   agent owns this disposable guest), keeps sessions from updating packages, and resets the
   machine identity so every session gets its own:

   ```sh
   curl -fsSL https://raw.githubusercontent.com/dartbrowser/dartbox/main/templates/ubuntu/prepare-template.sh \
       | dartctl file push "Ubuntu Agent" /root/prepare-template.sh
   dartctl exec "Ubuntu Agent" --cmd /bin/bash /root/prepare-template.sh
   ```

6. Install your agent's tools as the `agent` user, for example a command line agent from
   npm or pip, a browser for web tasks, and the languages your tasks need. Log in to
   nothing and store no secrets: see [Secrets](Agents.md#secrets).
7. Shut the guest down (`sudo poweroff`). The template is ready:

   ```sh
   SESSION=$(dartctl session create "Ubuntu Agent")
   dartctl session wait "$SESSION"
   dartctl exec "$SESSION" --cmd /usr/bin/uname -a
   dartctl session destroy "$SESSION"
   ```

## macOS template (Apple silicon)

1. **Create a New Virtual Machine** → **Virtualize** → **macOS**, and let DartBox download
   the latest macOS.
2. Set up the first account. On macOS 27 hosts and guests, DartBox can do it without the
   Setup Assistant:

   ```sh
   dartctl start "macOS Agent" --persistent --provision-username agent \
       --provision-password-stdin --provision-ssh --provision-auto-login
   ```

   On older versions, start it with **Run and Save Changes** and go through the Setup
   Assistant, then turn on Remote Login in System Settings.
3. Install your agent's tools, then shut down.

Agents reach a macOS session through SSH or through its screen. A session gets its own MAC
address, shown in its network settings; find its IP address in `/var/db/dhcpd_leases` on
your Mac.

## Windows template

Follow UTM's [Windows guide](https://docs.getutm.app/guides/windows/), starting the
installation with **Run and Save Changes**, and install the guest tools it describes, which
include the QEMU guest agent. Commands then run with Windows paths, for example
`dartctl exec "$SESSION" --cmd C:\\Windows\\System32\\cmd.exe /c ver`.

## Updating a template

Start it with **Run and Save Changes** or `dartctl start TEMPLATE --persistent`, update it,
and shut it down. Sessions created afterwards start from the new version; running sessions
keep the version they were created from.

Keep templates small and boring: everything in a template is copied into every session,
including anything an agent should not see.
