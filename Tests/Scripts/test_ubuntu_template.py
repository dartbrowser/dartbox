#!/usr/bin/env python3
"""Tests for scripts/ubuntu-template.sh, with stand-ins for curl, hdiutil, osascript, dartctl, sysctl,
uname and sleep, and fixtures shaped like Ubuntu's release list and cloud image folders. Runs on Linux
or macOS without a network: python3 Tests/Scripts/test_ubuntu_template.py (needs PyYAML).

The real download, checksum and setup disk are checked on macOS by the install job in CI."""
import base64
import hashlib
import os
import shutil
import subprocess
import sys
import tarfile
import tempfile

import yaml

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
SCRIPT = os.path.join(ROOT, 'scripts', 'ubuntu-template.sh')
PREPARE = os.path.join(ROOT, 'templates', 'ubuntu', 'prepare-template.sh')
HERE = tempfile.mkdtemp(prefix='dartbox-ubuntu-test-')
results = []

STUBS = {
    'curl': r'''#!/bin/bash
# fake curl: serves Ubuntu's and GitHub's URLs from $FIX; supports -o, -C - and -f like the real one
out=""; url=""; resume=0
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift ;; -C) resume=1; shift ;; --proto|--retry|--connect-timeout|-w) shift ;;
    -*) ;; *) url="$1" ;;
  esac; shift
done
echo "[curl] $url" >> "$LOG"
[ -n "$FAKE_OFFLINE" ] && exit 6
case "$url" in
  https://changelogs.ubuntu.com/meta-release) src="$FIX/meta-release" ;;
  https://cloud-images.ubuntu.com/releases/*) src="$FIX/${url#https://cloud-images.ubuntu.com/releases/}" ;;
  https://raw.githubusercontent.com/dartbrowser/dartbox/main/templates/ubuntu/prepare-template.sh) src="$PREPARE" ;;
  *) exit 22 ;;
esac
[ -f "$src" ] || exit 22
if [ -n "$FAKE_IMAGE_CORRUPT" ] && [[ "$url" == *.img ]]; then printf 'QFI\373broken' > "$out"; exit 0; fi
if [ "$resume" = 1 ] && [ -f "$out" ] && [ "$(wc -c < "$out")" -ge "$(wc -c < "$src")" ]; then exit 22; fi  # 416
if [ -n "$FAKE_CUT" ] && [[ "$url" == *.img ]]; then head -c 1000 "$src" > "$out"; exit 18; fi
if [ -n "$out" ]; then cp "$src" "$out"; else cat "$src"; fi
''',
    'dartctl': r'''#!/bin/bash
# fake dartctl: the template runs for a few status checks, then stops; sessions answer
echo "[dartctl] $*" >> "$LOG"
case "$1" in
  start) echo started > "$STATE/vm-state"; echo 0 > "$STATE/checks" ;;
  status) c=$(( $(cat "$STATE/checks" 2>/dev/null || echo 0) + 1 )); echo $c > "$STATE/checks"
          if [ "$c" -gt "${FAKE_RUN_CHECKS:-12}" ]; then echo stopped; else cat "$STATE/vm-state" 2>/dev/null || echo stopped; fi ;;
  session) case "$2" in create) echo "Ubuntu Agent-1a2b3c4d" ;; wait) echo 10.0.2.15 ;; destroy) echo destroyed ;; esac ;;
  exec) [ -n "$FAKE_EXEC_FAIL" ] && exit 1; exit 0 ;;
esac
''',
    'hdiutil': r'''#!/bin/bash
# fake hdiutil makehybrid: records the options and keeps the folder as a tar, to inspect it
echo "[hdiutil] $*" >> "$LOG"
out=""; src=""; label=""
while [ $# -gt 0 ]; do
  case "$1" in -o) out="$2"; shift ;; -default-volume-name) label="$2"; shift ;; makehybrid|-*) ;; *) src="$1" ;; esac; shift
done
echo "$label" > "$STATE/volume-name"
tar -cf "$out" -C "$src" .
''',
    'osascript': r'''#!/bin/bash
# fake osascript: tells the three DartBox scripts apart, keeps them, and answers like DartBox
script="$(cat)"; n=$(( $(ls "$STATE"/script-*.applescript 2>/dev/null | wc -l) + 1 ))
printf '%s\n' "$script" > "$STATE/script-$n.applescript"
shift  # the "-"
echo "[osascript $n] $*" >> "$LOG"
case "$script" in
  *"name of every virtual machine"*) [ -n "$FAKE_NO_DARTBOX" ] && { echo "execution error: Not authorized (-1743)" >&2; exit 1; }; printf '%s\n' "${FAKE_VM_NAMES:-}" ;;
  *"make new virtual machine"*) [ -n "$FAKE_CREATE_FAIL" ] && { echo "execution error: DartBox got an error: cannot read the file (-54)" >&2; exit 1; }; echo "AAAA-1111-VM" ;;
  *"update configuration"*) echo "$*" >> "$STATE/updates" ;;
  *) echo "unexpected script" >&2; exit 1 ;;
esac
''',
    'sleep': r'''#!/bin/sh
exit 0
''',
    'sysctl': r'''#!/bin/sh
[ "$2" = "hw.optional.arm64" ] && { echo "${FAKE_ARM64:-1}"; exit 0; }; exit 1
''',
    'uname': r'''#!/bin/sh
[ "$1" = "-s" ] && { echo Darwin; exit 0; }; exec /bin/uname "$@"
''',
}

META_RELEASE = '''Dist: jammy
Name: Jammy Jellyfish
Version: 22.04.5 LTS
Date: Thu, 21 April 2022 22:04:00 UTC
Supported: 1
Description: This is the 22.04.5 LTS release
Release-File: http://archive.ubuntu.com/ubuntu/dists/jammy/Release

Dist: noble
Name: Noble Numbat
Version: 24.04.3 LTS
Date: Thu, 25 April 2024 15:26:00 UTC
Supported: 1
Description: This is the 24.04.3 LTS release
Release-File: http://archive.ubuntu.com/ubuntu/dists/noble/Release

Dist: plucky
Name: Plucky Puffin
Version: 25.04
Date: Thu, 17 April 2025 16:04:00 UTC
Supported: 0
Description: This is the 25.04 release

Dist: questing
Name: Questing Quokka
Version: 25.10
Date: Thu, 09 October 2025 16:04:00 UTC
Supported: 1
Description: This is the 25.10 release

Dist: resolute
Name: Resolute Raccoon
Version: 26.04.1 LTS
Date: Thu, 23 April 2026 16:04:00 UTC
Supported: 1
Description: This is the 26.04.1 LTS release

Dist: stonking
Name: Stonking Stingray
Version: 26.10
Date: Thu, 15 October 2026 16:04:00 UTC
Supported: 1
Description: This is the 26.10 release
'''


def make_fixtures():
    os.makedirs(os.path.join(HERE, 'bin'))
    for name, text in STUBS.items():
        path = os.path.join(HERE, 'bin', name)
        with open(path, 'w') as f:
            f.write(text)
        os.chmod(path, 0o755)
    fix = os.path.join(HERE, 'fixtures')
    os.makedirs(fix)
    with open(os.path.join(fix, 'meta-release'), 'w') as f:
        f.write(META_RELEASE)
    for dist, version in (('noble', '24.04'), ('questing', '25.10'), ('resolute', '26.04'), ('stonking', '26.10')):
        folder = os.path.join(fix, dist, 'release')
        os.makedirs(folder)
        sums = []
        for arch in ('amd64', 'amd64v3', 'arm64'):
            name = f'ubuntu-{version}-server-cloudimg-{arch}.img'
            data = b'QFI\xfb' + os.urandom(200000)
            with open(os.path.join(folder, name), 'wb') as f:
                f.write(data)
            digest = hashlib.sha256(data).hexdigest()
            sums += [f'{digest} *{name}', f'{digest} *ubuntu-{version}-server-cloudimg-{arch}.tar.gz']
        with open(os.path.join(folder, 'SHA256SUMS'), 'w') as f:
            f.write('\n'.join(sums) + '\n')

def run(args=(), piped=False, **env):
    tmp = tempfile.mkdtemp(prefix='ubt-')
    state, cache = os.path.join(tmp, 'state'), os.path.join(tmp, 'cache')
    os.makedirs(state)
    e = dict(os.environ)
    e.update({'PATH': os.path.join(HERE, 'bin') + ':' + os.environ['PATH'], 'FIX': os.path.join(HERE, 'fixtures'),
              'STATE': state, 'LOG': os.path.join(state, 'log'), 'PREPARE': PREPARE, 'HOME': tmp,
              'DARTBOX_UBUNTU_CACHE': cache, 'DARTCTL_PATH': os.path.join(HERE, 'bin', 'dartctl'), 'TMPDIR': tmp})
    e.update({k: str(v) for k, v in env.items()})
    if piped:
        p = subprocess.run(['bash', '-s', '--'] + list(args), input=open(SCRIPT).read(), capture_output=True, text=True, env=e, cwd=tmp)
    else:
        p = subprocess.run(['bash', SCRIPT] + list(args), capture_output=True, text=True, env=e, cwd=tmp)
    log = open(e['LOG']).read() if os.path.exists(e['LOG']) else ''
    return p, log, state, cache


def check(name, ok, detail=''):
    results.append(ok)
    print(('PASS ' if ok else 'FAIL ') + name + ('' if ok else f'\n      {detail}'))


def osa_calls(log):
    return [l for l in log.splitlines() if l.startswith('[osascript')]


def seed_files(state, log):
    """the setup disk the script built: the fake hdiutil keeps it as a tar"""
    line = [l for l in log.splitlines() if l.startswith('[hdiutil]')][-1]
    out = line.split(' -o ')[1].split(' ')[0]
    return out



make_fixtures()

# 1. Apple silicon, defaults: the newest LTS, arm64, the whole flow
p, log, state, cache = run()
out = p.stdout + p.stderr
check('default run succeeds', p.returncode == 0, out[-800:])
check('picks Ubuntu 26.04.1 LTS (resolute), not 26.10', 'Ubuntu 26.04.1 LTS (resolute) for Apple silicon' in out, out[:600])
check('downloads the arm64 image from cloud-images', '[curl] https://cloud-images.ubuntu.com/releases/resolute/release/ubuntu-26.04-server-cloudimg-arm64.img' in log, log)
calls = osa_calls(log)
check('asks DartBox for its virtual machines first', calls and calls[0].startswith('[osascript 1]'), calls)
create = [c for c in calls if 'aarch64' in c]
check('creates the VM: name, aarch64, image, setup disk, 4096 MiB, 4 cores',
      len(create) == 1 and create[0].split('] ', 1)[1].startswith('Ubuntu Agent aarch64 ') and create[0].endswith(' 4096 4') and 'ubuntu-26.04-server-cloudimg-arm64.img' in create[0] and 'dartbox-setup.iso' in create[0], calls)
updates = open(os.path.join(state, 'updates')).read().split('\n') if os.path.exists(os.path.join(state, 'updates')) else []
check('grows the disk to 64 GiB, then removes the setup disk', updates[:2] == ['AAAA-1111-VM 65536', 'AAAA-1111-VM 0'], updates)
dc = [l for l in log.splitlines() if l.startswith('[dartctl]')]
check('starts the template keeping its changes', '[dartctl] start AAAA-1111-VM --persistent' in dc, dc[:3])
check('checks with a session and destroys it', any('session create AAAA-1111-VM --ttl 30' in l for l in dc) and any(l.startswith('[dartctl] exec Ubuntu Agent-1a2b3c4d --cmd /usr/bin/test -f /var/lib/dartbox/template-ready') for l in dc) and any('session destroy' in l for l in dc), dc)
check('says it is ready, with the next commands', 'Ubuntu 26.04.1 LTS is ready in DartBox as "Ubuntu Agent".' in out and 'dartctl session create "Ubuntu Agent"' in out, out[-600:])
check('removes the downloaded image once DartBox has its copy', not any(f.endswith('.img') for f in os.listdir(cache)), os.listdir(cache))
check('setup disk is named cidata', open(os.path.join(state, 'volume-name')).read().strip() == 'cidata')
# the AppleScripts themselves
create_script = open(os.path.join(state, 'script-2.applescript')).read()
check('create script: QEMU, VirtIO disks, raw setup disk, a display',
      'backend:qemu' in create_script and '{source:systemImage, interface:VirtIO}' in create_script and '{source:setupImage, raw:true, interface:VirtIO}' in create_script and 'displays:{{dynamic resolution:true}}' in create_script and 'tell application id "com.dartbrowser.dartbox.DartBox"' in create_script)
for i in range(1, 5):
    sc = open(os.path.join(state, f'script-{i}.applescript')).read()
    balanced = sc.count('on run argv') == sc.count('end run') == 1 and sc.count('tell application') == sc.count('end tell') and sc.count('with timeout') == sc.count('end timeout') and sc.count('if ') - sc.count('end if') == sc.count(' then ') - sc.count('then\n') + sc.count('end if') - sc.count('end if')
    check(f'AppleScript {i} has balanced blocks', sc.count('on run argv') == 1 and sc.count('end run') == 1 and sc.count('tell application') == sc.count('end tell') and sc.count('with timeout') == sc.count('end timeout'))

# 2. the cloud-init seed: valid YAML, the right keys, the prepare script inside, the netplan file
p2, log2, state2, cache2 = run(['--prepare-only'])
iso = os.path.join(cache2, 'dartbox-setup.iso')
check('--prepare-only succeeds without DartBox', p2.returncode == 0 and os.path.exists(iso) and not osa_calls(log2), (p2.stdout + p2.stderr)[-500:])
tf = tarfile.open(iso)
ud = tf.extractfile('./user-data').read().decode()
md = yaml.safe_load(tf.extractfile('./meta-data').read())
check('user-data starts with #cloud-config', ud.startswith('#cloud-config\n'))
cfg = yaml.safe_load(ud)
check('user-data parses and has the keys', set(['hostname', 'users', 'write_files', 'runcmd', 'power_state', 'package_update', 'package_upgrade']) <= set(cfg) and cfg['users'] == [], sorted(cfg))
files = {f['path']: f for f in cfg['write_files']}
prep = files.get('/root/prepare-template.sh', {})
check('prepare script is embedded, byte for byte', prep.get('encoding') == 'b64' and base64.b64decode(prep['content']) == open(PREPARE, 'rb').read() and prep.get('permissions') == '0700')
net = yaml.safe_load(files['/etc/netplan/90-dartbox.yaml']['content'])
check('netplan matches any wired card by name, with DHCP', net['network']['ethernets']['dartbox-en']['match']['name'] == 'en*' and net['network']['ethernets']['dartbox-en']['dhcp4'] is True and files['/etc/netplan/90-dartbox.yaml']['permissions'] == '0600', net)
check('runcmd runs the prepare script without the desktop', cfg['runcmd'][0] == ['env', 'DARTBOX_DESKTOP=0', 'bash', '/root/prepare-template.sh'], cfg['runcmd'])
check('runcmd removes the MAC-bound netplan file and turns cloud-init off', ['rm', '-f', '/root/prepare-template.sh', '/etc/netplan/50-cloud-init.yaml'] in cfg['runcmd'] and ['touch', '/etc/cloud/cloud-init.disabled'] in cfg['runcmd'])
check('switches off only when ready', cfg['power_state'] == {'mode': 'poweroff', 'message': 'DartBox template ready', 'timeout': 60, 'condition': 'test -f /var/lib/dartbox/template-ready'}, cfg['power_state'])
check('meta-data has an instance ID and hostname', str(md['instance-id']).startswith('dartbox-') and md['local-hostname'] == 'ubuntu-agent', md)
check('--prepare-only keeps the image for the next run', any(f.endswith('-arm64.img') for f in os.listdir(cache2)), os.listdir(cache2))

# 3. --desktop
p3, log3, state3, cache3 = run(['--desktop', '--prepare-only'])
cfg3 = yaml.safe_load(tarfile.open(os.path.join(cache3, 'dartbox-setup.iso')).extractfile('./user-data').read())
check('--desktop asks the prepare script for the desktop', cfg3['runcmd'][0][1] == 'DARTBOX_DESKTOP=1', cfg3['runcmd'][0])

# 4. Intel Mac
p4, log4, state4, cache4 = run(FAKE_ARM64=0)
out4 = p4.stdout + p4.stderr
create4 = [c for c in osa_calls(log4) if 'x86_64' in c]
check('Intel: amd64 image (not amd64v3), x86_64 VM', p4.returncode == 0 and '-amd64.img' in log4 and '-amd64v3.img' not in log4 and len(create4) == 1 and 'for Intel' in out4, out4[-400:])

# 5. other releases
p5, log5, *_ = run(['--release', 'latest', '--prepare-only'])
check('--release latest picks 26.10', 'Ubuntu 26.10 (stonking)' in p5.stdout, p5.stdout[:400])
p6, log6, *_ = run(['--release', '24.04', '--prepare-only'])
check('--release 24.04 picks noble', 'Ubuntu 24.04.3 LTS (noble)' in p6.stdout, p6.stdout[:400])
p7, *_ = run(['--release', '20.04', '--prepare-only'])
check('--release with no match fails clearly', p7.returncode != 0 and 'lists no release that matches "20.04"' in p7.stderr, p7.stderr)

# 6. a new release without cloud images yet: falls back to the one before
fix = os.path.join(HERE, 'fixtures', 'resolute')
shutil.move(fix, fix + '.away')
try:
    p8, log8, *_ = run(['--prepare-only'])
finally:
    shutil.move(fix + '.away', fix)
check('falls back to the previous LTS when the newest has no images yet', p8.returncode == 0 and 'Ubuntu 24.04.3 LTS (noble)' in p8.stdout and 'Ubuntu 26.04.1 LTS has no arm64 cloud image yet' in p8.stderr, (p8.stdout + p8.stderr)[:600])

# 7. failures
p9, log9, *_ = run(FAKE_VM_NAMES='Ubuntu Agent\nOther')
check('an existing template name stops it before downloading', p9.returncode != 0 and 'already has a virtual machine named "Ubuntu Agent"' in p9.stderr and '.img' not in log9, p9.stderr)
p10, log10, *_ = run(['--name', 'Ubuntu Agent 2'], FAKE_VM_NAMES='Ubuntu Agent')
check('--name avoids it', p10.returncode == 0 and 'ready in DartBox as "Ubuntu Agent 2"' in p10.stdout, p10.stderr[-300:])
p11, log11, state11, cache11 = run(FAKE_IMAGE_CORRUPT=1)
check('a wrong download is refused and removed', p11.returncode != 0 and "does not match Ubuntu's SHA256SUMS" in p11.stderr and not os.listdir(cache11), (p11.stderr, os.listdir(cache11)))
p12, log12, state12, cache12 = run(FAKE_CUT=1)
check('a cut download is kept to continue', p12.returncode != 0 and 'The download stopped (curl error 18)' in p12.stderr and any(f.endswith('.part') for f in os.listdir(cache12)), (p12.stderr, os.listdir(cache12)))
p13, log13, *_ = run(FAKE_NO_DARTBOX=1)
check('no permission to control DartBox: a clear message', p13.returncode != 0 and 'allow Terminal to control it' in p13.stderr, p13.stderr)
p14, *_ = run(FAKE_CREATE_FAIL=1)
check('DartBox refusing to make the VM: says so, with its error', p14.returncode != 0 and 'cannot read the file' in p14.stderr and 'could not make the virtual machine' in p14.stderr, p14.stderr)
p15, *_ = run(FAKE_RUN_CHECKS=3)
check('a template that stops at once is reported', p15.returncode != 0 and 'stopped right after it started' in p15.stderr, p15.stderr)
p16, *_ = run(FAKE_RUN_CHECKS=100000)
check('a template that never finishes times out', p16.returncode != 0 and 'did not finish setting up in time' in p16.stderr, p16.stderr)
p17, log17, *_ = run(FAKE_EXEC_FAIL=1)
check('a session that does not answer is reported, and destroyed', p17.returncode != 0 and 'did not answer' in p17.stderr and 'session destroy' in log17, p17.stderr)
for bad, msg in ((['--memory', '512'], 'at least 1024'), (['--disk', '8'], 'at least 16'), (['--release', 'jammy'], 'must be lts, latest'), (['--bogus'], 'unknown option')):
    pb, *_ = run(bad + ['--prepare-only'])
    check(f'rejects {" ".join(bad)}', pb.returncode != 0 and msg in pb.stderr, pb.stderr)
ph, *_ = run(['--help'])
check('--help prints the header', ph.returncode == 0 and 'curl -fsSL https://dartbrowser.com/dartbox/ubuntu.sh | bash' in ph.stdout and '--desktop' in ph.stdout, ph.stdout[:300])

# 8. piped, as the website runs it: no file of its own, so the prepare script comes from GitHub
p18, log18, state18, cache18 = run(['--prepare-only'], piped=True)
check('piped with arguments: fetches the prepare script from GitHub', p18.returncode == 0 and '[curl] https://raw.githubusercontent.com/dartbrowser/dartbox/main/templates/ubuntu/prepare-template.sh' in log18, (p18.stdout + p18.stderr)[-400:])
p19, log19, *_ = run([], piped=True)
check('piped with no arguments (bash 5 here): the whole flow', p19.returncode == 0 and 'is ready in DartBox' in p19.stdout, (p19.stdout + p19.stderr)[-400:])

# 9. a second run reuses a finished download
tmp_cache = tempfile.mkdtemp()
pa, loga, *_ = run(['--prepare-only'], DARTBOX_UBUNTU_CACHE=tmp_cache)
pb2, logb, *_ = run(['--prepare-only'], DARTBOX_UBUNTU_CACHE=tmp_cache)
check('a second run reuses the checked download', pb2.returncode == 0 and 'Already downloaded' in pb2.stdout and logb.count('.img') == 0, pb2.stdout)


shutil.rmtree(HERE, ignore_errors=True)
print(f'{sum(results)}/{len(results)} passed')
sys.exit(0 if all(results) else 1)
