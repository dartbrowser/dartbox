# Running AI agents in DartBox

DartBox gives each agent a *session*: a disposable copy of a [template](Templates.md) that the
agent controls completely and that is deleted when the work is done. Your orchestrator, or
you, drive sessions with `dartctl`, which comes with DartBox.

## The life of a session

```sh
# a copy of the template, started in disposable mode, deleted by `session gc` after 2 hours
SESSION=$(dartctl session create "Ubuntu Agent" --ttl 120)

# wait for the guest agent, which prints the guest's IP addresses when it answers
dartctl session wait "$SESSION"

# give the agent its task, and the one secret it needs
dartctl file push "$SESSION" /home/agent/task.md < task.md
printf 'export MY_AGENT_API_KEY=%s\n' "$MY_AGENT_API_KEY" | dartctl file push "$SESSION" /home/agent/.agent-env

# run the agent as the agent user; dartctl returns its exit status
dartctl exec "$SESSION" --cmd /usr/bin/sudo -u agent -i bash -c 'source ~/.agent-env && my-agent --task task.md'

# take only what you need out of the session
dartctl file pull "$SESSION" /home/agent/report.md > report.md

# stop it at once and delete it with everything the agent did
dartctl session destroy "$SESSION"
```

Commands run in the guest as root, through the QEMU guest agent; `--cmd` takes the rest of
the line, starting with the absolute path of the program. Standard output and error come
back when the command ends.

`session create` options:

| Option | Effect |
| --- | --- |
| `--name NAME` | Name of the session (default: template name and a random suffix) |
| `--ttl MINUTES` | Time to live: `dartctl session gc` destroys the session afterwards |
| `--offline` | Remove every network device from the session |
| `--memory MIB`, `--cpus N` | Resources of this session |
| `--no-start` | Create the session without starting it |

Other commands: `dartctl session list [--json]`, `dartctl session destroy --all`,
`dartctl session destroy --expired`, `dartctl ip-address SESSION`.

A session is an instant APFS clone of the template with new MAC addresses, so you can run
several from one template at once. It always runs in disposable mode, and its notes record
that it is a session: `session destroy` refuses to delete anything else.

## Agents that use the screen

Agents that work from screenshots, such as computer use models, can drive any guest. Give
them one with a desktop: the desktop version of the [Ubuntu template](Templates.md#ubuntu-in-one-command),
or a Windows or macOS template.

```sh
curl -fsSL https://dartbrowser.com/dartbox/ubuntu.sh | bash -s -- --desktop
```

Then, in a session:

```sh
dartctl screenshot "$SESSION" > screen.png
dartctl input click "$SESSION" 640 400
dartctl input click "$SESSION" 640 400 --button right
dartctl input type "$SESSION" "hello from the agent"
```

Positions are in pixels of the screenshot. If a screenshot fails, make sure the
session's window is open in DartBox.

## Secrets

Templates are copied into every session, so keep API keys and logins out of them. Give a
session only the secrets its task needs, when it starts, as a file pushed into the guest
like `.agent-env` above: unlike a command line argument, it is not visible to other
processes on your Mac. Use keys with the least access and the lowest spending limit that
work, since the agent can read and send anything in the guest. The file disappears with
the session.

## Network

In Sandbox Mode the guest is never bridged onto your network. With the default *Shared NAT*
policy it can open connections to the internet and to whatever your Mac can reach, and
nothing can connect to it except through port forwards. A QEMU guest can also reach
services that listen only on your Mac's loopback interface, at `10.0.2.2`. Use offline
sessions for tasks that need no network, and read the [security model](SecurityModel.md).

```sh
dartctl session create "Ubuntu Agent" --offline
```

To make every virtual machine offline, set **Settings → Sandbox → Guest network** to *Offline*.

## Cleaning up

Sessions created with `--ttl` are destroyed by `dartctl session gc`. Run it regularly with
launchd: copy [`scripts/launchd/com.dartbrowser.dartbox.session-gc.plist`](../scripts/launchd/com.dartbrowser.dartbox.session-gc.plist)
to `~/Library/LaunchAgents/`, adjust the path of `dartctl` in it, and load it:

```sh
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.dartbrowser.dartbox.session-gc.plist
```

## Emergency stop

If an agent misbehaves, stop everything at once:

```sh
dartctl panic                  # stop every VM and destroy every session
dartctl panic --keep-sessions  # stop every VM but keep the sessions to inspect them
```

In the app, **Stop All Virtual Machines** in the menu bar does the same as
`--keep-sessions`. Turn on the menu bar icon in **Settings → Application**.

## Using DartBox from your own programs

`dartctl` is a thin client of DartBox's AppleScript dictionary, which you can also use
directly, from AppleScript, JavaScript for Automation, or any language with Apple event
bindings. Open `DartBox.app` in Script Editor's *Open Dictionary* to browse it. Like
`dartctl`, it needs a logged-in desktop session and permission to control DartBox.
