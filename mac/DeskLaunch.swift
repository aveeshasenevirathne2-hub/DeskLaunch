import AppKit
import SwiftUI

@MainActor
final class Listener: ObservableObject {
    @Published var status = "Starting listener…"
    @Published var running = false
    @Published var mode = "auto"
    @Published var address = ""
    @Published var pairingAddress = ""
    @Published var code = ""
    @Published var wirelessResult = ""
    @Published var configuring = false
    private var process: Process?

    private var toolPaths: [String] {
        ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin",
         NSHomeDirectory() + "/Library/Android/sdk/platform-tools", "/usr/bin", "/bin"]
    }

    func executable(_ name: String) -> URL? {
        toolPaths.map { URL(fileURLWithPath: $0).appendingPathComponent(name) }.first {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }
    }

    func start() {
        guard process == nil else { return }
        guard let adb = executable("adb") else {
            status = "Install Android Platform Tools to connect your phone."
            return
        }
        let bundled = Bundle.main.resourceURL?.appendingPathComponent("Engine/scrcpy")
        let engine = bundled.flatMap { FileManager.default.isExecutableFile(atPath: $0.path) ? $0 : nil }
            ?? executable("scrcpy")
        guard let engine, let helper = Bundle.main.url(forAuxiliaryExecutable: "DeskLaunchListener") else {
            status = "The Mac installer needs the DeskLaunch mirror engine."
            return
        }
        let child = Process()
        let pipe = Pipe()
        child.executableURL = helper
        child.arguments = [adb.path, engine.path, mode]
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = toolPaths.joined(separator: ":")
        child.environment = environment
        child.standardOutput = pipe
        child.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self, weak child] handle in
            let bytes = handle.availableData
            if bytes.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            let message = String(decoding: bytes, as: UTF8.self).split(whereSeparator: \.isNewline).last.map(String.init)
            Task { @MainActor in
                guard let self, let child, self.process === child, let message else { return }
                self.status = message
            }
        }
        child.terminationHandler = { [weak self] finished in
            Task { @MainActor in
                guard let self, self.process === finished else { return }
                self.running = false
                self.process = nil
            }
        }
        do {
            try child.run()
            process = child
            running = true
            status = "Looking for Android devices…"
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            status = error.localizedDescription
        }
    }

    func stop() {
        guard let process, process.isRunning else { return }
        process.interrupt()
        status = "Stopping listener…"
    }

    func wireless(pair: Bool) async {
        guard !configuring, let adb = executable("adb") else {
            wirelessResult = "Android Platform Tools must be installed."
            return
        }
        let endpoint = (pair ? pairingAddress : address).trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^(\[[0-9A-Fa-f:%a-zA-Z]+\]|[A-Za-z0-9][A-Za-z0-9.-]*):[0-9]{1,5}$"#
        guard endpoint.range(of: pattern, options: .regularExpression) != nil,
              let port = endpoint.split(separator: ":").last.flatMap({ UInt16($0) }), port > 0 else {
            wirelessResult = "Enter the address and port shown on Android."
            return
        }
        let pin = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pair || (pin.count == 6 && pin.utf8.allSatisfy { (48...57).contains($0) }) else {
            wirelessResult = "Enter the six-digit pairing code."
            return
        }
        configuring = true
        if pair { code = "" }
        defer { configuring = false }
        wirelessResult = await Task.detached {
            let command = Process()
            let output = Pipe()
            let input = Pipe()
            command.executableURL = adb
            command.arguments = [pair ? "pair" : "connect", endpoint]
            command.standardOutput = output
            command.standardError = output
            if pair { command.standardInput = input }
            do {
                try command.run()
                if pair {
                    try? input.fileHandleForWriting.write(contentsOf: Data((pin + "\n").utf8))
                    try? input.fileHandleForWriting.close()
                }
                let data = output.fileHandleForReading.readDataToEndOfFile()
                command.waitUntilExit()
                return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            } catch { return error.localizedDescription }
        }.value
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    let listener = Listener()
    func applicationDidFinishLaunching(_ notification: Notification) { listener.start() }
    func applicationWillTerminate(_ notification: Notification) { listener.stop() }
}

@main
struct DeskLaunchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("DeskLaunch", id: "desklaunch") {
            Dashboard(listener: delegate.listener)
                .frame(minWidth: 510, minHeight: 440)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 680, height: 760)
    }
}

struct Dashboard: View {
    @ObservedObject var listener: Listener

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    Image(systemName: "display.2").font(.title)
                        .frame(width: 56, height: 56)
                        .glassEffect(.regular.tint(.blue.opacity(0.26)), in: .rect(cornerRadius: 18))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("DeskLaunch").font(.largeTitle.weight(.semibold))
                        Text("Open a desktop from Android Quick Settings").font(.callout).foregroundStyle(.secondary)
                    }
                }
                HStack(alignment: .center) {
                    Label(listener.status, systemImage: listener.running ? "dot.radiowaves.left.and.right" : "pause.circle")
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(listener.running ? "Stop listener" : "Start listener") {
                        if listener.running { listener.stop() } else { listener.start() }
                    }
                    .buttonStyle(.glassProminent)
                }
                .padding(15)
                .glassEffect(.regular, in: .rect(cornerRadius: 21))

                PhonePanel(listener: listener)
                Picker("Open as", selection: $listener.mode) {
                    Text("Automatic").tag("auto")
                    Text("App workspace").tag("workspace")
                    Text("Mirror").tag("mirror")
                }
                .pickerStyle(.segmented)
                .disabled(listener.running)
                DisclosureGroup("Set up Wi-Fi") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("On Android, enable Wireless debugging and open Pair device with pairing code.")
                            .foregroundStyle(.secondary)
                        TextField("Pairing address and port", text: $listener.pairingAddress)
                        SecureField("Six-digit code", text: $listener.code)
                        Button("Pair") { Task { await listener.wireless(pair: true) } }.buttonStyle(.glassProminent)
                        Divider()
                        TextField("Connection address from Wireless debugging", text: $listener.address)
                        Button("Connect") { Task { await listener.wireless(pair: false) } }.buttonStyle(.glass)
                        if !listener.wirelessResult.isEmpty { Text(listener.wirelessResult).font(.caption) }
                    }
                    .padding(.top, 10)
                    .disabled(listener.configuring)
                }
                .padding(14)
                .glassEffect(.regular, in: .rect(cornerRadius: 19))
                Text("For USB, plug in a data cable and approve USB debugging on your phone.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding(28)
            .padding(.top, 18)
        }
        .background {
            RadialGradient(colors: [.blue.opacity(0.21), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 500).ignoresSafeArea()
        }
    }
}
