// SSD-Monitor – Menüleisten-App für die SSD im UGREEN-Dock
// Liest nur SMART-Werte (smartctl), verändert nichts an der SSD.
import AppKit
import ServiceManagement

enum Cfg {
    static let smartctl = "/opt/homebrew/bin/smartctl"
    static let serial   = "00AA260500201544"   // Seriennummer ssd_dock
    static let warnTemp = 60                     // ab hier gelb
    static let maxTemp  = 70                     // ab hier Alarm
    static let interval: TimeInterval = 900      // alle 15 Minuten
    static let stateDir = NSHomeDirectory() + "/Library/Application Support/ssd-monitor"
    static let logPath  = stateDir + "/ssd-monitor.log"
    static let unsafePath = stateDir + "/unsafe_last"
}

struct Health {
    var disk = ""
    var model = ""
    var health = "?"
    var crit = "?"
    var temp = -1
    var used = -1
    var spare = -1
    var unsafe = -1
    var media = -1
}

// MARK: - Hilfsfunktionen (nur lesen)

func run(_ path: String, _ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return "" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

func val(_ out: String, _ prefix: String) -> String? {
    for line in out.split(separator: "\n") {
        let s = String(line)
        if s.hasPrefix(prefix), let r = s.range(of: ":") {
            return s[r.upperBound...].trimmingCharacters(in: .whitespaces)
        }
    }
    return nil
}

func num(_ s: String?) -> Int {
    Int((s ?? "").filter { $0.isNumber }) ?? -1
}

func findDisk() -> String? {
    let list = run("/usr/sbin/diskutil", ["list", "external", "physical"])
    for line in list.split(separator: "\n") where line.hasPrefix("/dev/disk") {
        guard let d = line.split(separator: " ").first.map({ String($0) }) else { continue }
        if run(Cfg.smartctl, ["-i", d]).contains(Cfg.serial) { return d }
    }
    return nil
}

func check() -> Health? {
    guard let disk = findDisk() else { return nil }
    let out = run(Cfg.smartctl, ["-H", "-A", "-i", disk])
    var h = Health()
    h.disk   = disk
    h.model  = val(out, "Model Number:") ?? "?"
    h.health = val(out, "SMART overall-health") ?? "?"
    h.crit   = val(out, "Critical Warning:") ?? "?"
    h.temp   = num(val(out, "Temperature:"))
    h.used   = num(val(out, "Percentage Used:"))
    h.spare  = num(val(out, "Available Spare:"))
    h.unsafe = num(val(out, "Unsafe Shutdowns:"))
    h.media  = num(val(out, "Media and Data Integrity Errors:"))
    return h
}

func appendLog(_ text: String) {
    let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd HH:mm:ss"
    let line = df.string(from: Date()) + " " + text + "\n"
    let url = URL(fileURLWithPath: Cfg.logPath)
    try? FileManager.default.createDirectory(atPath: Cfg.stateDir, withIntermediateDirectories: true)
    if let fh = try? FileHandle(forWritingTo: url) {
        fh.seekToEndOfFile()
        fh.write(Data(line.utf8))
        try? fh.close()
    } else {
        try? line.write(to: url, atomically: true, encoding: .utf8)
    }
}

func readUnsafeLast() -> Int? {
    guard let s = try? String(contentsOfFile: Cfg.unsafePath, encoding: .utf8) else { return nil }
    let n = num(s)
    return n >= 0 ? n : nil
}

func writeUnsafeLast(_ n: Int) {
    try? FileManager.default.createDirectory(atPath: Cfg.stateDir, withIntermediateDirectories: true)
    try? "\(n)\n".write(toFile: Cfg.unsafePath, atomically: true, encoding: .utf8)
}

func notify(_ text: String) {
    _ = run("/usr/bin/osascript", ["-e",
        "display notification \"\(text)\" with title \"SSD-Monitor\" sound name \"Basso\""])
}

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var timer: Timer?
    var lastAlert = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.title = "SSD …"
        refresh()
        timer = Timer.scheduledTimer(timeInterval: Cfg.interval, target: self,
                                     selector: #selector(refresh), userInfo: nil, repeats: true)
    }

    @objc func refresh() {
        Task {
            let h = await Task.detached { check() }.value
            self.update(h)
        }
    }

    func info(_ menu: NSMenu, _ text: String) {
        menu.addItem(NSMenuItem(title: text, action: nil, keyEquivalent: ""))
    }

    func update(_ h: Health?) {
        let menu = NSMenu()
        var alarms: [String] = []

        if let h {
            if h.health != "PASSED"    { alarms.append("Health: \(h.health)") }
            if h.crit != "0x00"        { alarms.append("Critical Warning: \(h.crit)") }
            if h.media > 0             { alarms.append("Datenfehler: \(h.media)") }
            if h.temp >= Cfg.maxTemp   { alarms.append("Temperatur: \(h.temp) °C") }
            if h.used >= 80            { alarms.append("Verschleiß: \(h.used) %") }
            if let last = readUnsafeLast(), h.unsafe > last {
                alarms.append("Neuer Unsafe Shutdown (\(last) → \(h.unsafe))")
            }
            if h.unsafe >= 0 { writeUnsafeLast(h.unsafe) }

            let dot = !alarms.isEmpty ? "🔴" : (h.temp >= Cfg.warnTemp ? "🟡" : "🟢")
            item.button?.title = "\(dot) \(h.temp)°"

            info(menu, "ssd_dock – \(h.model) (\(h.disk))")
            menu.addItem(.separator())
            info(menu, "Health: \(h.health)")
            info(menu, "Temperatur: \(h.temp) °C")
            info(menu, "Verschleiß: \(h.used) %")
            info(menu, "Reserve: \(h.spare) %")
            info(menu, "Unsafe Shutdowns: \(h.unsafe)")
            info(menu, "Datenfehler: \(h.media)")
            appendLog("\(h.disk) health=\(h.health) temp=\(h.temp)C used=\(h.used)% unsafe=\(h.unsafe) media=\(h.media)"
                      + (alarms.isEmpty ? "" : " ALARM: " + alarms.joined(separator: ", ")) + " [app]")
        } else {
            alarms.append("ssd_dock nicht gefunden")
            item.button?.title = "⚪️ SSD"
            info(menu, "ssd_dock nicht gefunden")
            appendLog("FEHLER: SSD nicht gefunden [app]")
        }

        if !alarms.isEmpty {
            menu.addItem(.separator())
            for a in alarms { info(menu, "⚠️ " + a) }
        }

        let df = DateFormatter(); df.dateFormat = "HH:mm"
        menu.addItem(.separator())
        info(menu, "Letzte Prüfung: \(df.string(from: Date()))")

        let now = NSMenuItem(title: "Jetzt prüfen", action: #selector(refresh), keyEquivalent: "r")
        now.target = self
        menu.addItem(now)

        let log = NSMenuItem(title: "Log öffnen", action: #selector(openLog), keyEquivalent: "l")
        log.target = self
        menu.addItem(log)

        let login = NSMenuItem(title: "Beim Login starten", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)

        item.menu = menu

        // Mitteilung nur, wenn sich der Alarm ändert (kein Spam alle 15 Min.)
        let key = alarms.joined(separator: ", ")
        if !alarms.isEmpty && key != lastAlert { notify(key) }
        lastAlert = key
    }

    @objc func openLog() {
        NSWorkspace.shared.open(URL(fileURLWithPath: Cfg.logPath))
    }

    @objc func toggleLogin() {
        let s = SMAppService.mainApp
        if s.status == .enabled { try? s.unregister() } else { try? s.register() }
        refresh()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
