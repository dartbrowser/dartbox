# Release guide

DartBox is released as source code: a release is a git tag and a GitHub release with notes.
There is no DMG to sign, notarize or upload. Users build the tag with
`./scripts/build_from_source.sh`.

## Before a release

1. Make sure the Build workflow passes on `main`.
2. Make sure prebuilt dependencies exist for the release's source tree, so users can build
   it in minutes:

   ```sh
   gh release view "deps-$(./scripts/dependencies_key.sh)"
   ```

   If not, run the Dependencies workflow (Actions → Dependencies → Run workflow) and wait
   for it.

While the repository is private, the macOS jobs of both workflows (building DartBox and its
dependencies) run only when started by hand with Run workflow, because GitHub bills macOS
minutes for private repositories. Once the repository is public, they also run on every push
to `main`, at no cost. Build provenance attestations are made only in a public repository.

## Making a release

1. In [Build.xcconfig](../Build.xcconfig), bump `MARKETING_VERSION` following
   [semantic versioning](https://semver.org) and `CURRENT_PROJECT_VERSION` by 1.
2. Commit only that change as `project: bumped version`, and tag the commit `vX.Y.Z` to
   match `MARKETING_VERSION`.
3. Push the commit and the tag.
4. On GitHub, create a release from the tag, titled `vX.Y.Z`, with notes in the format below.
   Mark it as a pre-release while DartBox is below 1.0.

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

## Building
* Build this release with `git checkout vX.Y.Z && ./scripts/build_from_source.sh --install`.
  See [Building from source](https://github.com/dartbrowser/dartbox/blob/main/Documentation/BuildFromSource.md).
```
