# Release guide

A DartBox release is a GitHub release with DartBox built for Apple silicon and Intel Macs,
its checksums and build attestations. The [installer](Install.md) downloads the latest one.
The [Build workflow](../.github/workflows/build.yml) publishes releases by itself; nobody
uploads anything by hand.

## How a release is made

On every push to `main`, the Build workflow:

1. builds DartBox for `arm64` and `x86_64` with `scripts/build_from_source.sh` on GitHub's
   Xcode 27 runner image, with the dependencies the [Dependencies workflow](../.github/workflows/dependencies.yml)
   published (or builds them itself when there are none yet);
2. launches the Apple silicon build and checks that it keeps running, and runs the unit tests;
3. if `MARKETING_VERSION` in [Build.xcconfig](../Build.xcconfig) has no release yet, publishes
   the release `vX.Y.Z` with `DartBox-macos-arm64.zip`, `DartBox-macos-x86_64.zip`,
   `SHA256SUMS` and a build provenance attestation of each zip, and marks it as the latest;
4. installs that release with `scripts/install.sh`, as a user would.

A version is published once. Pushes that do not change `MARKETING_VERSION` build and test, but
publish nothing.

Releases are not marked as pre-releases, even below 1.0, because GitHub's "latest release",
which the installer downloads, skips pre-releases. The `deps-<key>` releases of the
Dependencies workflow are pre-releases, so they never become the latest.

While the repository is private, the macOS jobs of both workflows run only when started by
hand with Run workflow, because GitHub bills macOS minutes for private repositories. Once the
repository is public, they run on every push to `main` at no cost. Build provenance
attestations and releases are made only in a public repository.

## Making a release

1. Write the notes in `Documentation/Releases/vX.Y.Z.md`, in the format below. The workflow
   adds an "Install or update" section.
2. In [Build.xcconfig](../Build.xcconfig), raise `MARKETING_VERSION` following
   [semantic versioning](https://semver.org) and `CURRENT_PROJECT_VERSION` by 1.
3. Commit both as `project: bumped version` and push to `main`.
4. Follow the Build workflow. When it is green, the release is out and the installer gets it.

If the build fails, fix it and push again: the version is still unreleased, so the next green
build publishes it.

## Release notes

DartBox shows the notes of its own version as "What's New" the first time it launches, and
parses them to do so (see [UTMReleaseHelper.swift](../Platform/UTMReleaseHelper.swift)):

* Each `## ` heading starts a section. The first section is shown up front without its
  title, so it must be `## Highlights`.
* Every line is a `* ` bullet. Inline Markdown is rendered; other lines are shown as raw text.
* A bullet that starts with `(macOS)` is shown only on macOS; other parenthesized prefixes
  hide the line in the app.

```
## Highlights
* **Feature name**: One or two sentences for a general audience.

## Notes
* Anything users must know or do, such as changed behaviour or requirements.

## Changes
* Component: What changed (#issue)
```
