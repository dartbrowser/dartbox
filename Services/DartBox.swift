//
// Copyright © 2026 Dart Browser. All rights reserved.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//

// DartBox additions to UTM live in this file where possible, so that merging
// changes from upstream UTM stays simple. See Documentation/DartBox.md.

import Foundation

/// Product-wide constants for DartBox, the Dart Browser edition of UTM.
enum DartBox {
    /// Name shown to the user.
    static let productName = "DartBox"

    /// Company website.
    static let websiteURL = URL(string: "https://dartbrowser.com")!

    /// Source code and issue tracker.
    static let repositoryURL = URL(string: "https://github.com/dartbrowser/dartbox")!

    /// Product documentation.
    static let documentationURL = URL(string: "https://github.com/dartbrowser/dartbox/tree/main/Documentation")!

    /// How to run AI agents in disposable virtual machines.
    static let agentGuideURL = URL(string: "https://github.com/dartbrowser/dartbox/blob/main/Documentation/Agents.md")!

    /// How to build a template virtual machine for agent sessions.
    static let templatesURL = URL(string: "https://github.com/dartbrowser/dartbox/blob/main/Documentation/Templates.md")!

    /// Where to get help.
    static let supportURL = URL(string: "https://dartbrowser.com/contact.html")!

    /// GitHub API URL of a release, followed by its tag (for example `v1.0.0`).
    static let releasesAPIURL = "https://api.github.com/repos/dartbrowser/dartbox/releases/tags/"

    /// URL scheme for links such as `dartbox://downloadVM?url=…`.
    static let urlScheme = "dartbox"

    /// Exposing virtual machines to other devices does not fit a sandbox, so DartBox never starts UTM's remote server.
    static let isRemoteServerAvailable = false
}

// MARK: - Sandbox policy

/// Dangerzone-style hardening that DartBox applies to every virtual machine when it starts.
///
/// The guest is treated as untrusted: it may be run by an AI agent with full control of it. By default
/// every run is disposable, nothing on the host is shared with the guest, and the guest is never bridged
/// onto the host's network. Each rule is read from the user defaults when a VM starts, so the policy can
/// be changed in Settings, with `defaults write`, or locked by a configuration profile.
struct DartSandboxPolicy: Hashable, Codable, Sendable {
    /// How the guest may reach the network.
    enum NetworkPolicy: String, CaseIterable, Codable, Sendable {
        /// Keep the VM's network devices, but never bridge the guest onto a network of the host.
        ///
        /// Nothing can connect to the guest except through port forwards, but the guest can connect to the
        /// internet and to whatever the host can reach. A QEMU guest also reaches services that listen only on
        /// the host's loopback interface, at 10.0.2.2.
        case nat = "NAT"
        /// Remove every network device: the guest is offline.
        case offline = "Offline"
        /// Use the VM's network settings as they are.
        case unrestricted = "Unrestricted"
    }

    /// User defaults keys.
    enum Key {
        static let isEnabled = "SandboxMode"
        static let isAlwaysDisposable = "SandboxAlwaysDisposable"
        static let isClipboardSharingBlocked = "SandboxBlockClipboard"
        static let isDirectorySharingBlocked = "SandboxBlockSharedDirectories"
        static let isUsbSharingBlocked = "SandboxBlockUSB"
        static let isCustomQemuArgumentsBlocked = "SandboxBlockCustomQEMUArguments"
        static let networkPolicy = "SandboxNetworkPolicy"
    }

    /// Master switch. When off, every rule below is relaxed and VMs run as they do in UTM.
    var isEnabled: Bool = true
    /// Discard every change made by the guest when the VM stops, unless a persistent run is asked for.
    var isAlwaysDisposable: Bool = true
    /// Do not share the host clipboard with the guest.
    var isClipboardSharingBlocked: Bool = true
    /// Do not share host directories with the guest.
    var isDirectorySharingBlocked: Bool = true
    /// Do not pass host USB devices to the guest.
    var isUsbSharingBlocked: Bool = true
    /// Do not start VMs with custom QEMU arguments, which could share host resources.
    var isCustomQemuArgumentsBlocked: Bool = true
    /// Network access of the guest.
    var networkPolicy: NetworkPolicy = .nat

    /// The default policy, with every protection on.
    init() {
    }

    /// Read the policy from user defaults; a missing key keeps its secure default.
    init(defaults: UserDefaults) {
        func value(_ key: String, default defaultValue: Bool) -> Bool {
            defaults.object(forKey: key) as? Bool ?? defaultValue
        }
        isEnabled = value(Key.isEnabled, default: true)
        isAlwaysDisposable = value(Key.isAlwaysDisposable, default: true)
        isClipboardSharingBlocked = value(Key.isClipboardSharingBlocked, default: true)
        isDirectorySharingBlocked = value(Key.isDirectorySharingBlocked, default: true)
        isUsbSharingBlocked = value(Key.isUsbSharingBlocked, default: true)
        isCustomQemuArgumentsBlocked = value(Key.isCustomQemuArgumentsBlocked, default: true)
        networkPolicy = defaults.string(forKey: Key.networkPolicy).flatMap(NetworkPolicy.init(rawValue:)) ?? .nat
    }

    /// The policy in effect now.
    static var current: DartSandboxPolicy {
        DartSandboxPolicy(defaults: .standard)
    }

    /// True if a configuration profile (MDM) forces the value of `key`, so it cannot be changed in Settings.
    static func isLocked(_ key: String) -> Bool {
        UserDefaults.standard.objectIsForced(forKey: key)
    }

    // MARK: Effective rules

    var forcesDisposableMode: Bool {
        isEnabled && isAlwaysDisposable
    }

    var blocksClipboardSharing: Bool {
        isEnabled && isClipboardSharingBlocked
    }

    var blocksDirectorySharing: Bool {
        isEnabled && isDirectorySharingBlocked
    }

    var blocksUsbSharing: Bool {
        isEnabled && isUsbSharingBlocked
    }

    var blocksCustomQemuArguments: Bool {
        isEnabled && isCustomQemuArgumentsBlocked
    }

    var blocksAllNetworking: Bool {
        isEnabled && networkPolicy == .offline
    }

    var blocksBridgedNetworking: Bool {
        isEnabled && networkPolicy != .unrestricted
    }

    /// Options to start a VM with under this policy.
    ///
    /// A run is made disposable unless it was asked to keep its changes (`bootPersistent`), boots into
    /// recovery, or is a remote session. When disposable mode is not available the start is refused rather
    /// than silently keeping the guest's changes.
    /// - Parameters:
    ///   - options: Options the caller asked for
    ///   - supportsDisposibleMode: The backend can run without saving changes
    /// - Returns: Options to start with
    func effectiveStartOptions(_ options: UTMVirtualMachineStartOptions, supportsDisposibleMode: Bool) throws -> UTMVirtualMachineStartOptions {
        guard forcesDisposableMode else {
            return options
        }
        if options.contains(.bootDisposibleMode) || options.contains(.bootPersistent) || options.contains(.bootRecovery) || options.contains(.remoteSession) {
            return options
        }
        guard supportsDisposibleMode else {
            throw DartSandboxError.disposableModeUnavailable
        }
        return options.union(.bootDisposibleMode)
    }

    /// Refuse to start a QEMU virtual machine whose settings would break the sandbox.
    @MainActor func validate(_ config: UTMQemuConfiguration) throws {
        if blocksCustomQemuArguments && config.qemu.additionalArguments.contains(where: { !$0.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            throw DartSandboxError.customQemuArgumentsBlocked
        }
        if blocksBridgedNetworking && !blocksAllNetworking && config.networks.contains(where: { $0.mode == .bridged }) {
            throw DartSandboxError.bridgedNetworkingBlocked
        }
    }

    #if os(macOS)
    /// Refuse to start an Apple virtual machine whose settings would break the sandbox.
    @MainActor func validate(_ config: UTMAppleConfiguration) throws {
        if blocksBridgedNetworking && !blocksAllNetworking && config.networks.contains(where: { $0.mode == .bridged }) {
            throw DartSandboxError.bridgedNetworkingBlocked
        }
    }
    #endif
}

/// Reasons DartBox refuses to start a virtual machine.
enum DartSandboxError: Error {
    case disposableModeUnavailable
    case customQemuArgumentsBlocked
    case bridgedNetworkingBlocked
    case disposableCopyUnavailable(String)
}

extension DartSandboxError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .disposableModeUnavailable:
            return NSLocalizedString("Sandbox Mode runs every virtual machine in disposable mode, which is not available for this one. Use Run and Save Changes to start it anyway, or turn off Always Disposable in Settings.", comment: "DartSandboxPolicy")
        case .customQemuArgumentsBlocked:
            return NSLocalizedString("Sandbox Mode does not start virtual machines with custom QEMU arguments, which could share host resources with the guest. Remove them in the QEMU settings of the virtual machine, or allow them in Settings.", comment: "DartSandboxPolicy")
        case .bridgedNetworkingBlocked:
            return NSLocalizedString("Sandbox Mode does not allow bridged networking, which puts the guest on your local network. Change the network mode to Shared Network or Emulated VLAN, or set the guest network to Unrestricted in Settings.", comment: "DartSandboxPolicy")
        case .disposableCopyUnavailable(let name):
            return String.localizedStringWithFormat(NSLocalizedString("Cannot make a disposable copy of %@. Disposable mode needs the virtual machine to be stored on the same APFS volume as your home folder.", comment: "DartSandboxPolicy"), name)
        }
    }
}

// MARK: - Start options

extension UTMVirtualMachineStartOptions {
    /// Keep the guest's changes even when Sandbox Mode makes runs disposable, to install or update a template.
    static let bootPersistent = Self(rawValue: 1 << 3)
}

// MARK: - QEMU configuration

@MainActor extension UTMQemuConfiguration {
    /// The sandbox policy of the current run, or of the last one when the VM is stopped.
    private var activeSandboxPolicy: DartSandboxPolicy? {
        qemu.sandboxPolicy
    }

    /// Clipboard sharing that is in effect for the current run.
    var isClipboardSharingActive: Bool {
        sharing.hasClipboardSharing && !(activeSandboxPolicy?.blocksClipboardSharing ?? false)
    }

    /// Directory sharing mode that is in effect for the current run.
    var activeDirectoryShareMode: QEMUFileShareMode {
        (activeSandboxPolicy?.blocksDirectorySharing ?? false) ? .none : sharing.directoryShareMode
    }

    /// True if USB devices may be passed to the guest in the current run.
    var isUsbSharingActive: Bool {
        !(activeSandboxPolicy?.blocksUsbSharing ?? false)
    }

    /// Network devices that are in effect for the current run.
    ///
    /// DartBox is not entitled to vmnet, so a Shared Network device (UTM's default on macOS) runs as an
    /// Emulated VLAN, which gives the guest the same NAT access to the internet. Host Only and Bridged
    /// devices are left as they are and refused when the VM starts.
    var activeNetworks: [UTMQemuConfigurationNetwork] {
        if activeSandboxPolicy?.blocksAllNetworking ?? false {
            return []
        }
        #if os(macOS)
        if !UTMCapabilities.current.contains(.hasVmnetEntitlement) {
            return networks.map { network in
                var network = network
                if network.mode == .shared {
                    network.mode = .emulated
                }
                return network
            }
        }
        #endif
        return networks
    }
}

// MARK: - Disposable copies of Apple virtual machine disks

#if os(macOS)
/// Disposable runs of Apple virtual machines on macOS versions without ephemeral disk overlays.
///
/// Each writable disk is replaced for the run by an APFS clone, which is made instantly, takes no space
/// until the guest writes to it, and is deleted when the VM stops. The original image is never written to.
enum DartDisposableStorage {
    /// Make a copy-on-write clone of a file.
    ///
    /// On a volume that supports cloning, `FileManager` clones a file instead of copying its data. The clone
    /// is refused anywhere else, rather than silently copying what may be a disk image of many gigabytes.
    /// - Parameters:
    ///   - sourceURL: File to clone
    ///   - destinationURL: Path of the clone, which must not exist
    static func cloneFile(at sourceURL: URL, to destinationURL: URL) throws {
        let keys: Set<URLResourceKey> = [.volumeIdentifierKey, .volumeSupportsFileCloningKey]
        let source = try sourceURL.resourceValues(forKeys: keys)
        let destination = try destinationURL.deletingLastPathComponent().resourceValues(forKeys: keys)
        guard source.volumeSupportsFileCloning == true,
              let sourceVolume = source.volumeIdentifier as? NSObject,
              let destinationVolume = destination.volumeIdentifier as? NSObject,
              sourceVolume.isEqual(destinationVolume) else {
            throw DartSandboxError.disposableCopyUnavailable(sourceURL.lastPathComponent)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
    }
}

extension UTMAppleConfigurationDrive {
    /// This drive backed by a disposable clone of its image in `directoryURL`.
    ///
    /// Read-only and removable drives are returned unchanged, as the guest cannot change them.
    func disposableClone(in directoryURL: URL) throws -> UTMAppleConfigurationDrive {
        guard !isReadOnly, !isExternal, let imageURL = imageURL else {
            return self
        }
        // snapshot layers need the overlays of macOS 27, a clone of the base image alone would lose them
        guard UTMAppleDiskImage.layerFileURLs(of: imageURL).isEmpty else {
            throw UTMAppleDiskImageError.snapshotsRequireNewerOS
        }
        let cloneURL = directoryURL.appendingPathComponent("\(id)-\(imageURL.lastPathComponent)")
        if !FileManager.default.fileExists(atPath: cloneURL.path) {
            try DartDisposableStorage.cloneFile(at: imageURL, to: cloneURL)
        }
        var drive = self
        drive.imageURL = cloneURL
        return drive
    }
}
#endif
