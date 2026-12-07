# Security model

DartBox runs AI agents in virtual machines on your Mac. It assumes that whatever runs in a
guest is hostile: the agent itself, anything it downloads, and anyone who manages to give it
instructions, for example through a web page it reads. Like Dangerzone, DartBox stacks
several independent layers of isolation, keeps nothing a guest touched, and lets as little as
possible out.

## What DartBox protects

- **Your Mac's files, accounts and keychain.** The guest has its own disk and operating
  system. No host folder is shared with it.
- **Your clipboard, devices and microphone.** Sandbox Mode shares no clipboard and no USB
  device. DartBox no longer has the entitlements for USB devices or the microphone, so macOS
  itself refuses them even if a setting is changed.
- **Your network from being joined.** The guest is never bridged onto your local network,
  and nothing can connect to it except through port forwards you configure. DartBox no longer
  has the entitlement for bridged networking.
- **The next task from this one.** Every run is disposable and every session is deleted, so
  malware, stolen tokens or a poisoned configuration do not survive into the next task.
- **Your template.** Sessions never write to their template; only *Run and Save Changes*
  does.

## Layers of isolation

1. **Hardware virtualization.** Guests run on Apple's Hypervisor or Virtualization
   frameworks, with their own kernel. To reach the Mac, malicious code must first break out
   of the virtual hardware, which is a much higher bar than escaping a container.
2. **The macOS App Sandbox.** As in UTM, QEMU does not run in the DartBox app: it runs in a
   separate sandboxed helper, which can open only the files DartBox hands it, such as the
   virtual machine's disks. A guest that breaks out of QEMU lands in that sandbox, not in
   your account.
3. **Fewer privileges.** DartBox drops UTM's entitlements for USB devices, bridged and
   vmnet networking, the microphone, and listening for network connections in the app, and
   it never starts UTM's remote server.
4. **Sandbox Mode.** When a virtual machine starts, DartBox applies its policy (see below)
   and refuses settings that would weaken it, such as custom QEMU arguments, which could add
   devices or shares behind the policy's back.
5. **Disposable state.** QEMU guests run in snapshot mode, with their writes in temporary
   files. Apple Virtualization guests write to ephemeral overlays on macOS 27, and to APFS
   clones of their disks on macOS 12 to 26. Their firmware variables are copied for the run
   too. All of it is deleted when the virtual machine stops. If DartBox crashes, the next
   launch deletes what an Apple Virtualization guest left, and macOS clears old temporary
   files.

## Sandbox Mode

Sandbox Mode is on by default. **Settings → Sandbox** shows each rule:

| Rule | Default | Effect |
| --- | --- | --- |
| Always run disposable | On | A run discards the guest's changes unless *Run and Save Changes* (or `--persistent`) is chosen |
| Block clipboard sharing | On | No SPICE or Virtualization clipboard sharing |
| Block shared directories | On | No VirtFS, WebDAV or VirtioFS share, even if the virtual machine has one |
| Block USB devices | On | No USB redirection or passthrough |
| Block custom QEMU arguments | On | Refuse to start a QEMU virtual machine that has them |
| Guest network | Shared NAT | *Shared NAT*: never bridged. *Offline*: no network device. *As configured*: no restriction |

The rules are user defaults in DartBox's domain, `com.dartbrowser.dartbox.DartBox`, so an
administrator can enforce them with a configuration profile; DartBox then shows them locked.

| Key | Type |
| --- | --- |
| `SandboxMode` | Boolean |
| `SandboxAlwaysDisposable` | Boolean |
| `SandboxBlockClipboard` | Boolean |
| `SandboxBlockSharedDirectories` | Boolean |
| `SandboxBlockUSB` | Boolean |
| `SandboxBlockCustomQEMUArguments` | Boolean |
| `SandboxNetworkPolicy` | String: `NAT`, `Offline` or `Unrestricted` |

## What comes out of a guest

Only what you, or your orchestrator, take out: command output and files with `dartctl exec`
and `dartctl file pull`, screenshots with `dartctl screenshot`, and what you see on the
guest's display. Treat all of it as untrusted. In particular, open documents an agent made
with care: [Dangerzone](https://dangerzone.rocks) can turn them into safe PDFs first.

## What DartBox does not protect against

Know these limits before you give an agent a task:

- **The network.** With *Shared NAT*, the guest can connect to the internet and to whatever
  your Mac can reach, including devices on your local network. A QEMU guest also reaches
  services that listen only on your Mac's loopback interface, at `10.0.2.2`; an Apple
  Virtualization guest reaches services that listen on all of your Mac's interfaces. Use
  offline sessions when a task needs no network, keep sensitive services off your Mac or
  behind authentication, and consider a firewall that filters the guest's traffic.
- **What you give the agent.** Secrets, files and instructions you pass into a session can
  be read and sent anywhere the network allows. Give each session only what its task needs.
- **Bugs in the hypervisor and QEMU.** A guest that exploits one can reach whatever the
  sandboxed helper can, which is much less than your account. Keep macOS and DartBox up
  to date.
- **Programs that control DartBox.** Any program that you allow to control DartBox with
  Apple events, such as your terminal running `dartctl`, can start, read and delete
  virtual machines. Allow it only for programs you trust.
- **Resource exhaustion.** A guest can use all of the memory and processors you give it, and
  its disposable writes take disk space on your Mac until it stops.
- **Misleading screens.** An agent that works from screenshots sees what the guest shows,
  which the guest controls.
- **Templates you update.** *Run and Save Changes* keeps everything, including anything
  malicious. Update templates only with software you trust, and never let an agent do it.

## Reporting a vulnerability

See [SECURITY.md](../SECURITY.md).
