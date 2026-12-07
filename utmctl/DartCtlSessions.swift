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

// DartBox commands for AI agents: disposable sessions, screen capture, input and an emergency stop.

import Foundation
import ArgumentParser
import ScriptingBridge
import Security

// MARK: - Session metadata

extension UTMCtl {
    /// What DartBox records about a session, kept in the notes of its virtual machine.
    struct SessionInfo: Equatable {
        /// UUID of the template the session was cloned from
        var template: String
        /// When the session was created
        var created: Date
        /// When `session gc` may destroy the session, if ever
        var expires: Date?

        private static let pattern = try! NSRegularExpression(pattern: #"\[dartbox-session template=([0-9A-Fa-f-]+) created=([0-9]+) expires=([0-9]+|never)\]"#)

        init(template: String, created: Date, expires: Date?) {
            self.template = template
            self.created = created
            self.expires = expires
        }

        /// Parse the metadata from the notes of a virtual machine
        init?(notes: String) {
            let range = NSRange(notes.startIndex..<notes.endIndex, in: notes)
            guard let match = Self.pattern.firstMatch(in: notes, range: range),
                  let templateRange = Range(match.range(at: 1), in: notes),
                  let createdRange = Range(match.range(at: 2), in: notes),
                  let expiresRange = Range(match.range(at: 3), in: notes),
                  let created = TimeInterval(notes[createdRange]) else {
                return nil
            }
            self.template = String(notes[templateRange])
            self.created = Date(timeIntervalSince1970: created)
            if let expires = TimeInterval(notes[expiresRange]) {
                self.expires = Date(timeIntervalSince1970: expires)
            } else {
                self.expires = nil
            }
        }

        /// Notes that hold this metadata
        var notes: String {
            let expiresValue = expires.map { String(Int($0.timeIntervalSince1970)) } ?? "never"
            return "[dartbox-session template=\(template) created=\(Int(created.timeIntervalSince1970)) expires=\(expiresValue)]"
        }

        /// True once the time to live of the session has passed
        func isExpired(at date: Date = Date()) -> Bool {
            guard let expires = expires else {
                return false
            }
            return expires <= date
        }

        /// A short random suffix for session names
        static func randomSuffix() -> String {
            String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased()
        }
    }

    enum SessionError: Error, LocalizedError {
        case templateNotStopped(String)
        case notASession(String)
        case stopTimedOut(String)
        case waitTimedOut(String)
        case noGuestAgent(String)
        case noTarget

        var errorDescription: String? {
            switch self {
            case .templateNotStopped(let name): return "The template '\(name)' must be stopped before a session can be created from it."
            case .notASession(let name): return "'\(name)' is not a DartBox session. Use `dartctl delete` to delete other virtual machines."
            case .stopTimedOut(let name): return "'\(name)' did not stop in time."
            case .waitTimedOut(let name): return "The guest agent of '\(name)' did not respond in time. Make sure qemu-guest-agent is installed in the template."
            case .noGuestAgent(let name): return "'\(name)' uses the Apple backend, which has no guest agent. Connect to the guest with SSH, or use screenshot and input."
            case .noTarget: return "Specify one or more sessions, --all, or --expired."
            }
        }
    }
}

extension UTMAPICommand {
    /// Session metadata of a virtual machine, or nil if it is not a session
    func sessionInfo(of vm: UTMScriptingVirtualMachine, in application: UTMScriptingApplication) -> UTMCtl.SessionInfo? {
        return withErrorsSilenced(application) { () -> UTMCtl.SessionInfo? in
            guard let configuration = vm.configuration as? [AnyHashable: Any], let notes = configuration["notes"] as? String else {
                return nil
            }
            return UTMCtl.SessionInfo(notes: notes)
        }
    }

    /// Every session with its metadata
    func sessions(in application: UTMScriptingApplication) -> [(vm: UTMScriptingVirtualMachine, info: UTMCtl.SessionInfo)] {
        let list = (application.virtualMachines!() as? [UTMScriptingVirtualMachine]) ?? []
        return list.compactMap { vm in
            sessionInfo(of: vm, in: application).map { (vm: vm, info: $0) }
        }
    }

    /// Stop a virtual machine at once, without waiting for the guest to shut down
    func forceStop(_ vm: UTMScriptingVirtualMachine) {
        // only the QEMU backend can kill its process, which also stops a VM that is still starting
        vm.stopBy!(vm.backend! == .qemu ? .kill : .force)
    }

    /// Wait until a virtual machine is stopped
    func waitUntilStopped(_ vm: UTMScriptingVirtualMachine, timeout: TimeInterval) throws {
        let deadline = Date().addingTimeInterval(timeout)
        while vm.status! != .stopped {
            guard Date() < deadline else {
                throw UTMCtl.SessionError.stopTimedOut(vm.name!)
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
    }

    /// Stop a session if it is running and delete it with all its data
    func destroySession(_ vm: UTMScriptingVirtualMachine, timeout: TimeInterval = 60) throws {
        let name = vm.name!
        if vm.status! != .stopped {
            forceStop(vm)
            try waitUntilStopped(vm, timeout: timeout)
        }
        vm.delete!()
        guard !UTMCtl.EventErrorHandler.shared.hasFailed else {
            throw ExitCode.failure
        }
        print("destroyed \(name)")
    }
}

// MARK: - Sessions

extension UTMCtl {
    struct Session: ParsableCommand {
        static var configuration = CommandConfiguration(
            abstract: "Disposable sessions for AI agents: copies of a template virtual machine that are thrown away after use.",
            discussion: "A session is a clone of a stopped template (an instant APFS copy) that always runs in disposable mode. Run commands in it with `dartctl exec`, move files with `dartctl file push` and `dartctl file pull`, and remove it with `dartctl session destroy`.",
            subcommands: [SessionCreate.self, SessionList.self, SessionWait.self, SessionDestroy.self, SessionGC.self]
        )
    }

    struct SessionCreate: UTMAPICommand {
        static var configuration = CommandConfiguration(
            commandName: "create",
            abstract: "Create a session from a template virtual machine and start it.",
            discussion: "Prints the name of the session, which the other commands take as the virtual machine."
        )

        @OptionGroup var environment: EnvironmentOptions

        @Argument(help: "Either the UUID or the complete name of the template virtual machine, which must be stopped.")
        var template: String

        @Option(help: "Name of the session. Defaults to the name of the template followed by a random suffix.")
        var name: String?

        @Option(help: ArgumentHelp("Time to live: `dartctl session gc` destroys the session once this many minutes have passed.", valueName: "minutes"))
        var ttl: Int?

        @Flag(help: "Remove every network device from the session, so the guest is offline.")
        var offline: Bool = false

        @Option(help: ArgumentHelp("Memory of the session.", valueName: "MiB"))
        var memory: Int?

        @Option(help: "Number of CPU cores of the session.")
        var cpus: Int?

        @Flag(help: "Create the session without starting it.")
        var noStart: Bool = false

        func validate() throws {
            if let ttl = ttl, ttl <= 0 {
                throw ValidationError("--ttl must be a positive number of minutes")
            }
            if let memory = memory, memory <= 0 {
                throw ValidationError("--memory must be a positive number of MiB")
            }
            if let cpus = cpus, cpus < 0 {
                throw ValidationError("--cpus must not be negative")
            }
        }

        func run(with application: UTMScriptingApplication) throws {
            let templateVM = try virtualMachine(withIdentifier: template, in: application)
            guard templateVM.status! == .stopped else {
                throw SessionError.templateNotStopped(templateVM.name!)
            }
            let now = Date()
            let info = SessionInfo(template: templateVM.id!(), created: now, expires: ttl.map { now.addingTimeInterval(TimeInterval($0) * 60) })
            let sessionName = name ?? "\(templateVM.name!)-\(SessionInfo.randomSuffix())"
            var configuration: [String: Any] = ["name": sessionName, "notes": info.notes]
            if offline {
                configuration["networkInterfaces"] = [Any]()
            }
            if let memory = memory {
                configuration["memory"] = memory
            }
            if let cpus = cpus {
                configuration["cpuCores"] = cpus
            }
            templateVM.duplicateTo!(nil, withProperties: ["configuration": configuration])
            guard !EventErrorHandler.shared.hasFailed else {
                throw ExitCode.failure
            }
            let session = try virtualMachine(withIdentifier: sessionName, in: application)
            if !noStart {
                // a session never keeps its changes
                session.startSaving!(false, recovery: false, provisioning: nil, environment: nil)
                guard !EventErrorHandler.shared.hasFailed else {
                    throw ExitCode.failure
                }
            }
            print(sessionName)
        }
    }

    struct SessionList: UTMAPICommand {
        static var configuration = CommandConfiguration(
            commandName: "list",
            abstract: "List the sessions."
        )

        @OptionGroup var environment: EnvironmentOptions

        @Flag(help: "Output the list as JSON.")
        var json: Bool = false

        func run(with application: UTMScriptingApplication) throws {
            let all = sessions(in: application)
            let formatter = ISO8601DateFormatter()
            if json {
                let rows = all.map { session -> [String: Any] in
                    var row: [String: Any] = ["id": session.vm.id!(),
                                              "name": session.vm.name!,
                                              "status": session.vm.status!.statusName,
                                              "template": session.info.template,
                                              "created": formatter.string(from: session.info.created),
                                              "expired": session.info.isExpired()]
                    if let expires = session.info.expires {
                        row["expires"] = formatter.string(from: expires)
                    }
                    return row
                }
                let data = try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])
                print(String(data: data, encoding: .utf8) ?? "[]")
            } else {
                print("UUID                                 Status   Expires              Name")
                for session in all {
                    let status = session.vm.status!.statusName.padding(toLength: 8, withPad: " ", startingAt: 0)
                    var expires = session.info.expires.map { formatter.string(from: $0) } ?? "never"
                    if session.info.isExpired() {
                        expires = "expired"
                    }
                    print("\(session.vm.id!()) \(status) \(expires.padding(toLength: 20, withPad: " ", startingAt: 0)) \(session.vm.name!)")
                }
            }
        }
    }

    struct SessionWait: UTMAPICommand {
        static var configuration = CommandConfiguration(
            commandName: "wait",
            abstract: "Wait until the guest agent of a session answers, then print its IP addresses.",
            discussion: "Commands that run in the guest, such as exec and file, need the QEMU guest agent, which is ready some time after the guest starts."
        )

        @OptionGroup var environment: EnvironmentOptions

        @OptionGroup var identifer: VMIdentifier

        @Option(help: ArgumentHelp("Give up after this many seconds.", valueName: "seconds"))
        var timeout: Int = 300

        func run(with application: UTMScriptingApplication) throws {
            let vm = try virtualMachine(forIdentifier: identifer, in: application)
            guard vm.backend! == .qemu else {
                throw SessionError.noGuestAgent(vm.name!)
            }
            let deadline = Date().addingTimeInterval(TimeInterval(timeout))
            repeat {
                let addresses = withErrorsSilenced(application) {
                    vm.queryIp!()
                }
                if !addresses.isEmpty {
                    for address in addresses {
                        print(address)
                    }
                    return
                }
                Thread.sleep(forTimeInterval: 2)
            } while Date() < deadline
            throw SessionError.waitTimedOut(vm.name!)
        }
    }

    struct SessionDestroy: UTMAPICommand {
        static var configuration = CommandConfiguration(
            commandName: "destroy",
            abstract: "Stop sessions at once and delete them with all their data (there is no confirmation)."
        )

        @OptionGroup var environment: EnvironmentOptions

        @Argument(help: "UUIDs or names of the sessions.")
        var names: [String] = []

        @Flag(help: "Destroy every session.")
        var all: Bool = false

        @Flag(help: "Destroy the sessions whose time to live has passed.")
        var expired: Bool = false

        func validate() throws {
            guard all || expired || !names.isEmpty else {
                throw SessionError.noTarget
            }
        }

        func run(with application: UTMScriptingApplication) throws {
            var targets: [UTMScriptingVirtualMachine] = []
            if all || expired {
                for session in sessions(in: application) where all || session.info.isExpired() {
                    targets.append(session.vm)
                }
            }
            for identifier in names {
                let vm = try virtualMachine(withIdentifier: identifier, in: application)
                guard sessionInfo(of: vm, in: application) != nil else {
                    throw SessionError.notASession(identifier)
                }
                if !targets.contains(where: { $0.id!() == vm.id!() }) {
                    targets.append(vm)
                }
            }
            for vm in targets {
                try destroySession(vm)
            }
        }
    }

    struct SessionGC: UTMAPICommand {
        static var configuration = CommandConfiguration(
            commandName: "gc",
            abstract: "Destroy the sessions whose time to live has passed.",
            discussion: "Run this regularly, for example from a launchd agent, so that sessions created with --ttl do not outlive it."
        )

        @OptionGroup var environment: EnvironmentOptions

        func run(with application: UTMScriptingApplication) throws {
            for session in sessions(in: application) where session.info.isExpired() {
                try destroySession(session.vm)
            }
        }
    }
}

// MARK: - Screen and input

extension UTMCtl {
    struct Screenshot: UTMAPICommand {
        static var configuration = CommandConfiguration(
            abstract: "Write a PNG image of the primary display of a running virtual machine to standard output.",
            discussion: "Example: dartctl screenshot my-session > screen.png. On the Apple backend the display window of the virtual machine must be open."
        )

        @OptionGroup var environment: EnvironmentOptions

        @OptionGroup var identifer: VMIdentifier

        func run(with application: UTMScriptingApplication) throws {
            let vm = try virtualMachine(forIdentifier: identifer, in: application)
            let url = Self.exchangeDirectory().appendingPathComponent("dartctl-screen-\(UUID().uuidString).png")
            defer {
                try? FileManager.default.removeItem(at: url)
            }
            vm.captureScreenTo!(url)
            guard !EventErrorHandler.shared.hasFailed else {
                throw ExitCode.failure
            }
            try FileHandle.standardOutput.write(contentsOf: try Data(contentsOf: url))
        }

        /// A directory that both dartctl and DartBox can write to: their shared app group container if there is one.
        static func exchangeDirectory() -> URL {
            if let task = SecTaskCreateFromSelf(nil),
               let groups = SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil) as? [String],
               let group = groups.first,
               let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
                let directory = container.appendingPathComponent("Library/Caches", isDirectory: true)
                try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                return directory
            }
            return FileManager.default.temporaryDirectory
        }
    }

    struct Input: ParsableCommand {
        static var configuration = CommandConfiguration(
            abstract: "Send keyboard and mouse input to a running virtual machine, for agents that use the screen.",
            subcommands: [InputType.self, InputClick.self]
        )
    }

    struct InputType: UTMAPICommand {
        static var configuration = CommandConfiguration(
            commandName: "type",
            abstract: "Type text as a sequence of keystrokes."
        )

        @OptionGroup var environment: EnvironmentOptions

        @OptionGroup var identifer: VMIdentifier

        @Argument(help: "Text to type.")
        var text: String

        func run(with application: UTMScriptingApplication) throws {
            let vm = try virtualMachine(forIdentifier: identifer, in: application)
            vm.inputKeystrokeText!(text, withModifiers: [])
        }
    }

    struct InputClick: UTMAPICommand {
        static var configuration = CommandConfiguration(
            commandName: "click",
            abstract: "Click at a position of the screen, in pixels of the image `dartctl screenshot` writes."
        )

        enum Button: String, ExpressibleByArgument, CaseIterable {
            case left
            case right
            case middle

            var scriptingValue: UTMScriptingMouseButton {
                switch self {
                case .left: return .left
                case .right: return .right
                case .middle: return .middle
                }
            }
        }

        @OptionGroup var environment: EnvironmentOptions

        @OptionGroup var identifer: VMIdentifier

        @Argument(help: "Horizontal position.")
        var x: Int

        @Argument(help: "Vertical position.")
        var y: Int

        @Option(help: "Mouse button.")
        var button: Button = .left

        @Option(help: "Monitor, starting at 1.")
        var monitor: Int = 1

        func run(with application: UTMScriptingApplication) throws {
            let vm = try virtualMachine(forIdentifier: identifer, in: application)
            vm.inputMouseClickAt!([NSNumber(value: x), NSNumber(value: y)], to: monitor, withMouseButton: button.scriptingValue)
        }
    }
}

// MARK: - Emergency stop

extension UTMCtl {
    struct Panic: UTMAPICommand {
        static var configuration = CommandConfiguration(
            abstract: "Emergency stop: stop every running virtual machine at once and destroy every session.",
            discussion: "Templates and other virtual machines are stopped but kept. Disposable runs lose all their changes."
        )

        @OptionGroup var environment: EnvironmentOptions

        @Flag(help: "Stop the sessions but do not destroy them.")
        var keepSessions: Bool = false

        func run(with application: UTMScriptingApplication) throws {
            let list = (application.virtualMachines!() as? [UTMScriptingVirtualMachine]) ?? []
            // stop everything first, so a slow deletion does not leave a guest running
            for vm in list where vm.status! != .stopped {
                withErrorsSilenced(application) {
                    forceStop(vm)
                }
                print("stopped \(vm.name!)")
            }
            if !keepSessions {
                for session in sessions(in: application) {
                    try destroySession(session.vm)
                }
            }
        }
    }
}

fileprivate extension UTMScriptingStatus {
    var statusName: String {
        switch self {
        case .stopped: return "stopped"
        case .starting: return "starting"
        case .started: return "started"
        case .pausing: return "pausing"
        case .paused: return "paused"
        case .resuming: return "resuming"
        case .stopping: return "stopping"
        @unknown default: return "unknown"
        }
    }
}
