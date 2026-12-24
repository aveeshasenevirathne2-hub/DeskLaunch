import Darwin
import Foundation

private let authority = "content://dev.desklaunch.android.bridge"
private let workspaceActivity = "dev.desklaunch.android/.WorkspaceActivity"
private var shouldStop = false

private struct Reply {
    let output: String
    let success: Bool
}

private func command(_ executable: String, arguments: [String], timeout: TimeInterval = 5, allowDuringShutdown: Bool = false) -> Reply {
    let child = Process()
    let output = Pipe()
    child.executableURL = URL(fileURLWithPath: executable)
    child.arguments = arguments
    child.standardOutput = output
    child.standardError = output
    child.standardInput = FileHandle.nullDevice
    do {
        try child.run()
    } catch {
        return Reply(output: error.localizedDescription, success: false)
    }
    let cutoff = ProcessInfo.processInfo.systemUptime + timeout
    while child.isRunning && ProcessInfo.processInfo.systemUptime < cutoff && (!shouldStop || allowDuringShutdown) {
        Thread.sleep(forTimeInterval: 0.03)
    }
    if child.isRunning {
        child.terminate()
        return Reply(output: "Android command timed out.", success: false)
    }
    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    return Reply(output: text.trimmingCharacters(in: .whitespacesAndNewlines), success: child.terminationStatus == 0)
}

private struct Session {
    let serial: String
    let request: String
    let child: Process
    let log: URL
    let folder: URL
    let needsWorkspace: Bool
    let started: TimeInterval
    var lastCheck: TimeInterval = 0
    var lastSuccess: TimeInterval
    var display: String?
}

private final class DesktopListener {
    let adb: String
    let scrcpy: String
    let mode: String
    let owner = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
    var session: Session?
    var previous = ""

    init(adb: String, scrcpy: String, mode: String) {
        self.adb = adb
        self.scrcpy = scrcpy
        self.mode = mode
    }

    func report(_ value: String) {
        guard value != previous else { return }
        previous = value
        FileHandle.standardOutput.write(Data((value + "\n").utf8))
    }

    func devices() -> [String] {
        let result = command(adb, arguments: ["devices", "-l"])
        return result.output.split(whereSeparator: \.isNewline).compactMap { row -> String? in
            let fields = row.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 2, fields[1] == "device" else { return nil }
            return String(fields[0])
        }.sorted { wireless($0) == wireless($1) ? $0 < $1 : !wireless($0) }
    }

    private func wireless(_ serial: String) -> Bool {
        serial.contains(":") || serial.contains("._adb-tls-connect")
    }

    private func call(_ serial: String, _ method: String, request: String? = nil) -> Reply {
        var arguments = ["-s", serial, "shell", "content", "call", "--uri", authority, "--method", method]
        if let request { arguments += ["--arg", request + ":" + owner] }
        return command(adb, arguments: arguments, allowDuringShutdown: method == "release")
    }

    func step() {
        if var active = session {
            update(&active)
            return
        }
        let connected = devices()
        guard !connected.isEmpty else { report("Waiting for an authorized USB or Wi-Fi connection."); return }
        var foundApp = false
        for serial in connected {
            let output = call(serial, "status").output
            if output.contains("state=idle") || output.contains("state=active") || output.contains("state=pending") {
                foundApp = true
            }
            guard output.contains("state=pending"),
                  let range = output.range(of: #"request=[0-9a-f-]{36}"#, options: .regularExpression) else { continue }
            let request = String(output[range].dropFirst("request=".count))
            if start(serial: serial, request: request) { return }
        }
        report(foundApp ? "Ready. Tap DeskLaunch in Android Quick Settings." : "Connected. Install and open DeskLaunch on Android.")
    }

    private func start(serial: String, request: String) -> Bool {
        guard call(serial, "claim", request: request).output.contains("accepted=true") else { return false }
        let version = Int(command(adb, arguments: ["-s", serial, "shell", "getprop", "ro.build.version.sdk"]).output) ?? 0
        let needsWorkspace = mode == "workspace" || (mode == "auto" && version < 37)
        var arguments = ["--serial", serial, "--window-title", "DeskLaunch", "--no-audio",
                         "--no-clipboard-autosync", "--keyboard=uhid", "--max-fps=60",
                         "--video-bit-rate=6M", "--video-buffer=20"]
        if mode != "mirror" {
            arguments.append("--new-display=1600x900/180")
            if !needsWorkspace && version >= 37 { arguments.append("--vd-desktop-mode") }
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("desklaunch-" + UUID().uuidString)
        let log = folder.appendingPathComponent("session.log")
        let child = Process()
        child.executableURL = URL(fileURLWithPath: scrcpy)
        child.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["ADB"] = adb
        child.environment = environment
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try Data().write(to: log)
            let handle = try FileHandle(forWritingTo: log)
            defer { try? handle.close() }
            child.standardOutput = handle
            child.standardError = handle
            child.standardInput = FileHandle.nullDevice
            try child.run()
            let now = ProcessInfo.processInfo.systemUptime
            session = Session(serial: serial, request: request, child: child, log: log,
                              folder: folder, needsWorkspace: needsWorkspace, started: now, lastSuccess: now)
            let transport = wireless(serial) ? "Wi-Fi" : "USB"
            report(mode == "mirror" ? "Opening Android mirror over \(transport)." : "Opening Android desktop over \(transport).")
        } catch {
            _ = call(serial, "release", request: request)
            try? FileManager.default.removeItem(at: folder)
            report("The Android window could not open. Check the connection and try again.")
        }
        return true
    }

    private func update(_ active: inout Session) {
        if !active.child.isRunning {
            let output = (try? String(contentsOf: active.log, encoding: .utf8)) ?? ""
            let status = output.contains("Device disconnected") ? "Android disconnected. Reconnect before starting another session."
                : active.child.terminationStatus != 0 ? "The desktop did not open. Try App workspace or Mirror mode."
                : "Desktop closed. Tap DeskLaunch to open it again."
            stop(reason: status)
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if active.display == nil, mode != "mirror" {
            let output = (try? String(contentsOf: active.log, encoding: .utf8)) ?? ""
            if let range = output.range(of: #"New display: [^\n]+\(id=[0-9]+\)"#, options: .regularExpression),
               let id = output[range].split(separator: "=").last?.dropLast(), Int(id) != nil {
                active.display = String(id)
                if active.needsWorkspace {
                    let response = command(adb, arguments: ["-s", active.serial, "shell", "am", "start",
                        "--display", String(id), "-n", workspaceActivity])
                    report(response.success && !response.output.contains("Error:")
                        ? "Android app workspace open. Tap the tile again to close it."
                        : "Display open. Use the Android launcher or try Mirror mode.")
                } else {
                    report("Android desktop open. Tap the tile again to close it.")
                }
            } else if now - active.started > 25 {
                stop(reason: "This phone did not create a desktop display. Try Mirror mode.")
                return
            }
        }
        if now - active.lastCheck > 2 {
            active.lastCheck = now
            let output = call(active.serial, "heartbeat", request: active.request).output
            if output.contains("accepted=true") {
                active.lastSuccess = now
            } else if output.contains("accepted=false") || now - active.lastSuccess > 12 {
                stop(reason: "Desktop closed. Tap DeskLaunch to open it again.")
                return
            }
        }
        session = active
    }

    func stop(reason: String) {
        guard let active = session else { return }
        session = nil
        if active.child.isRunning {
            active.child.interrupt()
            let deadline = ProcessInfo.processInfo.systemUptime + 3
            while active.child.isRunning && ProcessInfo.processInfo.systemUptime < deadline {
                Thread.sleep(forTimeInterval: 0.04)
            }
            if active.child.isRunning { active.child.terminate() }
        }
        _ = call(active.serial, "release", request: active.request)
        try? FileManager.default.removeItem(at: active.folder)
        report(reason)
    }
}

@main
struct DeskLaunchService {
    static func main() {
        guard CommandLine.arguments.count == 4 else { return }
        signal(SIGINT) { _ in shouldStop = true }
        signal(SIGTERM) { _ in shouldStop = true }
        let arguments = CommandLine.arguments
        let listener = DesktopListener(adb: arguments[1], scrcpy: arguments[2], mode: arguments[3])
        while !shouldStop {
            listener.step()
            Thread.sleep(forTimeInterval: listener.session == nil ? 1.4 : 0.7)
        }
        listener.stop(reason: "Listener stopped.")
    }
}
