## Getting Started
DartBox is Dart Browser's edition of [UTM](https://github.com/utmapp/UTM), made to run AI agents in disposable, isolated virtual machines. Read [How DartBox differs from UTM](Documentation/DartBox.md) and the [security model](Documentation/SecurityModel.md) first, then [build it from source](Documentation/BuildFromSource.md). The [issue tracker](https://github.com/dartbrowser/dartbox/issues) lists outstanding work.

Changes that are not specific to DartBox, such as bug fixes in the virtual machine backends, are best contributed to [UTM](https://github.com/utmapp/UTM) itself, following its own contribution guidelines, so that both projects benefit. DartBox merges new versions of UTM regularly.

## Style Guide
Most of the codebase is in Swift and should follow [Swift API design guidelines](https://www.swift.org/documentation/api-design-guidelines/). For older Objective-C code, we follow the [Coding Guidelines for Cocoa](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/CodingGuidelines/CodingGuidelines.html) which is important for seamless Swift interoperability (pay special attention to [naming conventions](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/CodingGuidelines/Articles/NamingMethods.html)).

We use Swift Concurrency extensively and adopt the async variants of APIs where possible. To keep things simple, we keep most UI related logic in @MainActor.

When committing changes use the title "component: short description" where "component" is the main component you are modifying. Make sure to detail in the commit the reasoning for the change and reference the bug that you are trying to resolve.

### Comment Style
Comments are used to provide a high level summary of subsequent code or to document a design decision that is not obvious from the code. Avoid over-commenting which can pollute the code base. If you are writing more lines of comment than code, see if the comments can be simplified. Avoid: narrative comment that describes a development or debug process that led to the code being written. Avoid: adding a comment after removing code to "justify" the code that was removed. Avoid: any comment that refers to AI session internal jargon, identifiers, or progress tracking. Avoid: making similar comments in multiple places (for example making the same comment in both the header and source file).

## Design Philosophy
- Secure by default: the guest is untrusted. A feature that shares anything of the host with the guest (files, clipboard, devices, network access, processes) must be off in Sandbox Mode, or follow a Sandbox Mode rule. Never weaken an existing rule to make a feature work.
- Prefer simplicity over options: it can be intimidating to see a wall of options when using a program for the first time. When you are tempted to add a new setting, option, configuration, or anything that requires user input ask the following question: will the majority of users need to touch this option? If the answer is no, consider choosing a safe default, putting it somewhere that is not immediately visible (e.g. menu bar or scripting interface), or even not implementing the feature at all. Avoid prompting the user for a choice unless absolutely needed.
- Avoid jargon, acronyms, and technical terms: things should be as clear as possible for most users. You can assume the user has basic technical knowledge but may not know what "JIT" means or why they should choose "Vulkan" over "OpenGL." On macOS you can use the .hint() qualifier to show tooltips to explain a field or control, but do not overly rely on this. Be descriptive: "SATA Drive" is preferred over just "SATA". Do not assume the technology name is known to the user: e.g. "GPU Acceleration" is preferred over "Venus Support". Since we are on Apple platforms, we also use Apple marketing terms over the technology name when possible: e.g. "Retina" over "HiDPI" and "Apple Silicon" over ARM64 (when referring to the host machine).
- Use standard technology when possible: UTM is built on shoulders of giants (QEMU, SPICE, etc). When modifying a third party project for integrating with UTM, follow the project's guidelines and design for upstreaming in mind. 
- Backwards compatibility: DartBox supports macOS 12+ (the iOS targets inherited from UTM are not supported) although we tend to keep newer features locked to newer operating systems to reduce the work needed for testing. Any large SwiftUI change should be tested on a macOS 12 machine to make sure it works as expected on older, buggier, SwiftUI releases.

## Dependency Projects
UTM is built on top of several open source projects such as QEMU and SPICE. All changes to dependent projects should be made with the intention of upstreaming. That means following the style and convention of the project. We maintain a [fork of QEMU](https://github.com/utmapp/qemu) with changes that have been either rejected upstream or picked up downstream from mainline. Every so often, we will merge the latest QEMU release into the fork.

Dependencies are always fetched from the upstream source release tar and patched with UTM changes. These patches are maintained in the UTM repository as long as they are not in the upstream release (after which, they are deleted). The exception is QEMU, which we base the patches off the latest release of the UTM fork.

The [build documentation](Documentation/BuildFromSource.md) contains steps for building the dependencies.

## AI Contribution Guidelines
We support contributions that are AI assisted but they must follow the following additional rules:

1. Each pull request must have a well defined scope (a single feature or bug fix). Do not submit large PRs containing multiple features/bug fixes.
2. The attribution policy below is followed.
3. **All code must be tested before opening a PR. In the description, mention the device and operating system(s) that the testing was performed on.**
    a. If the change is a bug fix: the test must first demonstrate the issue before the fix. After applying the fix, the test must demonstrate that the issue is resolved. Details of how the test is performed should be included in the description of the PR. If a human tested it, then a visual inspection is acceptable (e.g. "I looked at it before and after."). If an AI tested it, then details about how the test is performed must be included including screenshots of before/after if the error is visual.
    b. If the change is a new feature: the test must exercise all code paths of the feature including error paths. Details on the testing must be included with screenshots of the change if applicable.
    c. (Optional) If the change involves new UI elements or significant change to existing UI elements (i.e. not just adding a checkbox): it is recommended that you provide screenshot of the change in all supported configurations. For DartBox that is macOS 12, macOS 13, and macOS 26 or higher. Virtual machines are acceptable.
4. Do not touch unrelated files. Do not refactor unrelated code. Do not change headers/whitespace in unrelated files. Do not add logging to unrelated files.
5. If you introduce new logging, make sure they use the existing logging hooks (UTMLogging or logging). Give the log entries debug level unless they are errors or warnings. If the logging was only for testing/bring-up and would not benefit other users, remove them before committing.
6. Do not include any links, advertisement, or attribution to the tool used to generate the PR other than the trailers described below.

### Attribution
AI-assisted commits carry a trailer that names the tool and model, for example:

```
Assisted-by: AGENT_NAME:MODEL_VERSION
Co-Authored-By: MODEL_NAME <address>
```

A human reviews and takes responsibility for every change before it is merged.
