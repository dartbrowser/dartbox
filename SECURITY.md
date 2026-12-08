# Security policy

DartBox exists to keep what runs in a virtual machine away from the Mac that runs it, so we
take reports of anything that breaks that seriously.

## Reporting a vulnerability

Please report vulnerabilities privately, with GitHub's
[private vulnerability reporting](https://github.com/dartbrowser/dartbox/security/advisories/new),
not in a public issue. Include the DartBox commit, your macOS version, and the steps that
show the problem. We will acknowledge your report, keep you updated, and credit you when the
fix is published, unless you prefer otherwise.

In scope:

- a guest reading, changing or reaching anything on the host that the
  [security model](Documentation/SecurityModel.md) says it cannot;
- a way around a Sandbox Mode rule, or a disposable run or session that keeps changes;
- `dartctl` or the scripting interface acting on virtual machines it should not;
- the build and the releases: `scripts/install.sh`, `scripts/build_from_source.sh`, the
  published releases and dependencies, and their checksums and attestations;
- `scripts/ubuntu-template.sh` and the templates it makes, such as a way to make it use an
  image that Ubuntu did not publish.

Vulnerabilities in QEMU, SPICE or Apple's frameworks belong to those projects; please report
them there too, and tell us if DartBox needs a change.

## Supported versions

Fixes go into `main` and into the next release. Build from the latest release, or from
`main`, to get them.
