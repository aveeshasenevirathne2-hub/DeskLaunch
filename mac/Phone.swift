import SwiftUI
import AppKit

private func runADB(_ tool: URL, _ args: [String]) async throws -> String {
    try await Task.detached {
        let p = Process(), pipe = Pipe()
        p.executableURL = tool
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = pipe
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let value = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
        guard p.terminationStatus == 0 else { throw NSError(domain:"ADB", code:1, userInfo:[NSLocalizedDescriptionKey:value]) }
        return value
    }.value
}

private func quote(_ s: String) -> String {
    "'" + s.replacingOccurrences(of:"'",with:"'\\''") + "'"
}

struct PhonePanel: View {
    @ObservedObject var listener: Listener
    @State private var phones = [String]()
    @State private var serial = ""
    @State private var battery = "—"
    @State private var note = ""
    @State private var alerts = false
    @State private var rows = [[String]]()
    @State private var clips = false
    @State private var count = 0
    @State private var shots = false
    @State private var seen: Set<String>?
    @State private var folder = "/sdcard/"
    @State private var files = [String]()
    @State private var link = ""
    @State private var stream: Process?
    private let provider = ["shell","content","call","--uri","content://dev.desklaunch.android.bridge","--method"]

    func adb(_ args: [String]) async throws -> String {
        guard let tool = listener.executable("adb"), !serial.isEmpty else { throw CancellationError() }
        let id = serial
        let result = try await runADB(tool, ["-s",id]+args)
        guard id == serial else { throw CancellationError() }
        return result
    }

    func payload(_ args: [String]) async throws -> Data? {
        let s = try await adb(provider + args)
        guard let start = s.range(of:"payload="), let end = s.lastIndex(of:"}"), start.upperBound < end else { return nil }
        return Data(base64Encoded:String(s[start.upperBound..<end]))
    }

    func poll() async {
        guard let tool = listener.executable("adb") else { return }
        while !Task.isCancelled {
            do {
                let devices = try await runADB(tool, ["devices"])
                phones = devices.split(separator:"\n").filter{$0.hasSuffix("\tdevice")}.map{String($0.prefix(while:{$0 != "\t"}))}
                if !phones.contains(serial) { serial = "" }
                if !serial.isEmpty {
                    let info = try await adb(["shell","dumpsys battery | grep -m1 '  level:'"])
                    battery = info.components(separatedBy:"level: ").dropFirst().first?.prefix(while:{$0.isNumber}).description.appending("%") ?? "—"
                    if clips {
                        let pb = NSPasteboard.general
                        var args = ["clip"]
                        if count != pb.changeCount {
                            count = pb.changeCount
                            if !(pb.types ?? []).contains(where:{$0.rawValue.contains("Concealed") || $0.rawValue.contains("Transient")}),
                               let text = pb.string(forType:.string), !text.isEmpty, text.utf16.count <= 8000 {
                                args += ["--arg",Data(text.utf8).base64EncodedString()]
                            }
                        }
                        if let data = try await payload(args), clips, pb.changeCount == count,
                           let text = String(data:data,encoding:.utf8), !text.isEmpty {
                            pb.clearContents()
                            pb.setString(text,forType:.string)
                            count = pb.changeCount
                            if valid(text) { link = text }
                        }
                    }
                    if alerts {
                        let data = try await payload(["alerts"])
                        rows = alerts ? (data.flatMap{try? JSONDecoder().decode([[String]].self,from:$0)} ?? []) : []
                    }
                    if shots {
                        let list = try await adb(["shell","for d in /sdcard/DCIM/Screenshots /sdcard/Pictures/Screenshots; do if [ -d \"$d\" ]; then ls -1 \"$d\" | sed \"s|^|$d/|\"; fi; done"])
                        let current = Set(list.components(separatedBy:"\n").filter{$0.range(of:#"^/sdcard/(DCIM|Pictures)/Screenshots/[^/]+\.(png|jpg|jpeg|webp)$"#,options:[.regularExpression,.caseInsensitive]) != nil})
                        if var known = seen {
                            for path in current.subtracting(known) where shots {
                                try await receive(path)
                                known.insert(path)
                                seen = known
                            }
                        }
                        if shots { seen = current }
                    }
                }
            } catch { rows = []; battery = "—"; note = error.localizedDescription }
            try? await Task.sleep(for:.seconds(2))
        }
    }

    func action(_ job: @escaping @MainActor () async throws -> Void) {
        Task { do { try await job() } catch { note = error.localizedDescription } }
    }

    func receive(_ path:String) async throws {
        let dir = URL.downloadsDirectory.appendingPathComponent("DeskLaunch")
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let file = dir.appendingPathComponent(String(UUID().uuidString.prefix(8))+"-"+URL(fileURLWithPath:path).lastPathComponent)
        _ = try await adb(["pull",path,file.path])
        note = "Saved to Downloads/DeskLaunch · " + file.lastPathComponent
    }

    func browse(_ path:String) {
        action {
            let list = try await adb(["shell","ls -1p "+quote(path)])
            folder = path
            files = list.components(separatedBy:"\n").filter{!$0.isEmpty && !$0.dropLast().contains("/") && $0 != "../" && $0 != "./"}
        }
    }

    func send(_ file:URL) {
        action {
            guard file.isFileURL, try file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true else { throw CocoaError(.fileReadUnsupportedScheme) }
            _ = try await adb(["push",file.path,"/sdcard/Download/"+String(UUID().uuidString.prefix(6))+"-"+file.lastPathComponent])
            note = "Sent to phone Downloads · "+file.lastPathComponent
        }
    }

    func launch(_ camera:Bool) {
        guard let adb = listener.executable("adb"), let dir = Bundle.main.resourceURL else { return }
        let p = Process()
        p.executableURL = dir.appendingPathComponent("Engine/scrcpy")
        var env = ProcessInfo.processInfo.environment
        env["ADB"] = adb.path
        p.environment = env
        p.arguments = ["-s",serial,"--no-audio","--window-title=DeskLaunch Live","--no-clipboard-autosync"] + (camera ? ["--no-control","--video-source=camera","--camera-facing=front","--camera-size=1280x720"] : ["--max-size=1600","--max-fps=60","--push-target=/sdcard/Download/"])
        p.terminationHandler = { child in
            Task { @MainActor in
                if stream === child {
                    stream = nil
                    note = child.terminationStatus == 0 ? "" : "Stream ended. Check the phone connection and camera availability."
                }
            }
        }
        do { try p.run(); stream = p; note = camera ? "In OBS, capture DeskLaunch Live and start Virtual Camera." : "Use your mouse and keyboard in DeskLaunch Live." }
        catch { note = error.localizedDescription }
    }

    func valid(_ value:String) -> Bool {
        guard let url = URL(string:value), ["https","http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { return false }
        return true
    }

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Picker("Phone",selection:$serial) {
                    Text("Choose a connection").tag("")
                    ForEach(phones,id:\.self){Text($0).tag($0)}
                }
                Label(battery,systemImage:"battery.75percent").monospacedDigit()
            }
            if !serial.isEmpty {
                HStack {
                    if let stream { Button("Stop stream"){stream.terminate()} }
                    else {
                        Button("Mirror"){ launch(false) }
                        Button("Camera"){ launch(true) }
                    }
                    Button("Find phone"){action { _ = try await adb(provider+["ring"]); note = "Ring requested for 15 seconds." }}
                    Button("Silence"){action { _ = try await adb(provider+["quiet"]) }}
                }
                HStack {
                    Text("Playback")
                    ForEach(["backward.end.fill","play.fill","pause.fill","forward.end.fill","speaker.minus","speaker.plus"],id:\.self) { icon in
                        Button {
                            let key = ["backward.end.fill":"88","play.fill":"126","pause.fill":"127","forward.end.fill":"87","speaker.minus":"25","speaker.plus":"24"][icon]!
                            action { _ = try await adb(["shell","input","keyevent",key]) }
                        } label: { Image(systemName:icon) }
                    }
                }
                storage
                Toggle("Save new screenshots to Downloads/DeskLaunch",isOn:$shots).onChange(of:shots){seen=nil}
                Toggle("Share clipboard text while DeskLaunch is open on Android",isOn:$clips).onChange(of:clips){count=NSPasteboard.general.changeCount}
                HStack {
                    TextField("Paste a link or copy one on Android",text:$link)
                    Button("Open on Mac"){ if let url = URL(string:link){NSWorkspace.shared.open(url)} }.disabled(!valid(link))
                    Button("Open on phone"){action { _ = try await adb(["shell","am start -a android.intent.action.VIEW -d "+quote(link)]) }}.disabled(!valid(link))
                }
                Toggle("Mirror notifications",isOn:$alerts).onChange(of:alerts){rows=[]}
                if alerts {
                    if rows.isEmpty { Text("No alerts. Unlock Android and check notification access.").foregroundStyle(.secondary) }
                    ForEach(rows.indices,id:\.self){ i in
                        let item = rows[i]
                        if item.count == 3 {
                            VStack(alignment:.leading) {
                                Text(item[0]).font(.caption).foregroundStyle(.secondary)
                                Text(item[1]).bold()
                                Text(item[2])
                            }.frame(maxWidth:.infinity,alignment:.leading).padding(12).background(.thinMaterial,in:RoundedRectangle(cornerRadius:16))
                        }
                    }
                }
            }
            if !note.isEmpty { Text(note).font(.callout).textSelection(.enabled) }
        }
        .buttonStyle(.glass).toggleStyle(.switch)
        .padding(18).glassEffect(.regular,in:.rect(cornerRadius:24))
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in stream?.terminate() }
        .task { await poll() }
        .onChange(of:serial) {
            stream?.terminate()
            stream=nil
            shots=false; clips=false; alerts=false; rows=[]; files=[]; link=""; battery="—"; note=""; folder="/sdcard/"
        }
    }

    private var storage: some View {
        DisclosureGroup("Files and transfers") {
            VStack(alignment:.leading) {
                Button("Choose a file or drop it here") {
                    let panel = NSOpenPanel()
                    if panel.runModal() == .OK, let file = panel.url { send(file) }
                }.dropDestination(for:URL.self){ urls,_ in urls.forEach(send); return true }
                HStack {
                    Button("Browse"){browse(folder)}
                    Button("Up"){browse(String(folder.dropLast().reversed().drop(while:{$0 != "/"}).reversed()))}.disabled(folder=="/sdcard/")
                    Text(folder).lineLimit(1)
                }
                ScrollView {
                    LazyVStack(alignment:.leading) {
                        ForEach(files,id:\.self){ name in
                            Button {
                                let path = folder+name
                                if name.hasSuffix("/") { browse(path) } else { action { try await receive(path) } }
                            } label: { Label(name,systemImage:name.hasSuffix("/") ? "folder" : "arrow.down.circle") }
                        }
                    }
                }.frame(maxHeight:200)
            }
        }
    }
}
