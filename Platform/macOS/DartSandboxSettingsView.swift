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

import SwiftUI

/// Settings for DartBox Sandbox Mode, see `DartSandboxPolicy`.
struct DartSandboxSettingsView: View {
    private typealias Key = DartSandboxPolicy.Key

    @AppStorage(Key.isEnabled) private var isEnabled: Bool = true
    @AppStorage(Key.isAlwaysDisposable) private var isAlwaysDisposable: Bool = true
    @AppStorage(Key.isClipboardSharingBlocked) private var isClipboardSharingBlocked: Bool = true
    @AppStorage(Key.isDirectorySharingBlocked) private var isDirectorySharingBlocked: Bool = true
    @AppStorage(Key.isUsbSharingBlocked) private var isUsbSharingBlocked: Bool = true
    @AppStorage(Key.isCustomQemuArgumentsBlocked) private var isCustomQemuArgumentsBlocked: Bool = true
    @AppStorage(Key.networkPolicy) private var networkPolicy: DartSandboxPolicy.NetworkPolicy = .nat

    var body: some View {
        Form {
            Section(footer: Text("Settings apply the next time a virtual machine starts.").font(.footnote).foregroundColor(.secondary)) {
                Toggle("Sandbox Mode", isOn: $isEnabled)
                    .disabled(DartSandboxPolicy.isLocked(Key.isEnabled))
                    .help("Treat every guest as untrusted, for example when an AI agent has full control of it. Turn this off to run virtual machines as UTM does.")
            }
            Section(header: Text("Isolation")) {
                Toggle("Always run disposable", isOn: $isAlwaysDisposable)
                    .disabled(DartSandboxPolicy.isLocked(Key.isAlwaysDisposable))
                    .help("Discard every change made by the guest when the virtual machine stops. Use Run and Save Changes to update a template.")
                Toggle("Block clipboard sharing", isOn: $isClipboardSharingBlocked)
                    .disabled(DartSandboxPolicy.isLocked(Key.isClipboardSharingBlocked))
                    .help("The guest cannot read or change the clipboard of your Mac.")
                Toggle("Block shared directories", isOn: $isDirectorySharingBlocked)
                    .disabled(DartSandboxPolicy.isLocked(Key.isDirectorySharingBlocked))
                    .help("No folder of your Mac is made available inside the guest.")
                Toggle("Block USB devices", isOn: $isUsbSharingBlocked)
                    .disabled(DartSandboxPolicy.isLocked(Key.isUsbSharingBlocked))
                    .help("No USB device of your Mac is passed to the guest.")
                Toggle("Block custom QEMU arguments", isOn: $isCustomQemuArgumentsBlocked)
                    .disabled(DartSandboxPolicy.isLocked(Key.isCustomQemuArgumentsBlocked))
                    .help("Refuse to start QEMU virtual machines with custom arguments, which could share resources of your Mac with the guest.")
            }.disabled(!isEnabled)
            Section(header: Text("Network")) {
                Picker("Guest network", selection: $networkPolicy) {
                    Text("Shared NAT (never bridged)").tag(DartSandboxPolicy.NetworkPolicy.nat)
                    Text("Offline").tag(DartSandboxPolicy.NetworkPolicy.offline)
                    Text("As configured").tag(DartSandboxPolicy.NetworkPolicy.unrestricted)
                }
                .disabled(DartSandboxPolicy.isLocked(Key.networkPolicy))
                .help("Shared NAT keeps the network devices of a virtual machine but never puts the guest on your local network: nothing can connect to the guest, yet it can connect to the internet and to whatever your Mac can reach. Offline removes every network device.")
            }.disabled(!isEnabled)
        }
    }
}

struct DartSandboxSettingsView_Previews: PreviewProvider {
    static var previews: some View {
        DartSandboxSettingsView()
    }
}
