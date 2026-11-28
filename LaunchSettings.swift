import AppKit
import Foundation
import ServiceManagement
import XPC

enum LaunchSettings {
    private static let usbAgentLabel = "local.lucas.micflow.usb-launch"

    private static var usbAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(usbAgentLabel).plist")
    }

    static var launchAtLoginEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setLaunchAtLogin(_ enabled: Bool) -> String? {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                    try SMAppService.mainApp.unregister()
                }
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    static var usbAutoLaunchEnabled: Bool {
        FileManager.default.fileExists(atPath: usbAgentURL.path)
    }

    /// Installs or removes a user LaunchAgent that consumes macOS launchd IOKit XPC events
    /// properly via `MicFlow --usb-trigger` (never respawning or stealing focus).
    static func setUSBAutoLaunch(_ enabled: Bool) -> String? {
        let url = usbAgentURL
        let uid = getuid()
        if !enabled {
            _ = runLaunchctl(["bootout", "gui/\(uid)/\(usbAgentLabel)"])
            try? FileManager.default.removeItem(at: url)
            return nil
        }

        let execPath = Bundle.main.executableURL?.path ?? Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/MicFlow").path
        let plist: [String: Any] = [
            "Label": usbAgentLabel,
            "ProgramArguments": [execPath, "--usb-trigger"],
            "LaunchEvents": [
                "com.apple.iokit.matching": [
                    "dji-mic-mini-usb": [
                        "IOProviderClass": "IOUSBHostDevice",
                        "idVendor": USBReceiver.vendorID,
                        "idProduct": USBReceiver.productID
                    ]
                ]
            ]
        ]

        do {
            let dir = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: url, options: .atomic)
            _ = runLaunchctl(["bootout", "gui/\(uid)/\(usbAgentLabel)"])
            let code = runLaunchctl(["bootstrap", "gui/\(uid)", url.path])
            if code != 0 {
                return "launchd 注册返回状态码 \(code)"
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Runs when launchd invokes `MicFlow --usb-trigger` on USB attach.
    /// Drains the XPC event stream so launchd does not respawn every 10 seconds,
    /// and launches MicFlow silently (`open -g`) ONLY if it is not already running.
    static func runUSBTriggerIfNeeded() {
        guard CommandLine.arguments.contains("--usb-trigger") else { return }
        let queue = DispatchQueue(label: "local.lucas.micflow.usb-trigger")
        xpc_set_event_stream_handler("com.apple.iokit.matching", queue) { _ in
            let bundleID = Bundle.main.bundleIdentifier ?? "local.lucas.micflow"
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if others.isEmpty {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                proc.arguments = ["-g", "-a", Bundle.main.bundleURL.path]
                try? proc.run()
                proc.waitUntilExit()
            }
        }
        // Stay alive briefly to drain any queued XPC matching events, then exit cleanly.
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.2) {
            exit(0)
        }
        dispatchMain()
    }

    @discardableResult
    private static func runLaunchctl(_ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        } catch {
            return -1
        }
    }
}
