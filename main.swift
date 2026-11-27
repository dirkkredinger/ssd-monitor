// SSD-Monitor – Menüleisten-App für externe SSDs
// Erkennt alle externen Laufwerke automatisch und liest nur Werte aus
// (diskutil, smartctl). Verändert nichts an den Laufwerken.
import AppKit
import ServiceManagement
import DiskArbitration
import UserNotifications

enum Cfg {
    static let smartctl = "/opt/homebrew/bin/smartctl"
    static let diskutil = "/usr/sbin/diskutil"
    static let warnTemp = 60                     // ab hier gelb
    static let maxTemp  = 70                     // ab hier Alarm
    static let maxUsed  = 80                     // Verschleiß in % ab hier Alarm
    static let interval: TimeInterval = 900      // alle 15 Minuten
    static let stateDir = NSHomeDirectory() + "/Library/Application Support/ssd-monitor"
    static let logPath  = stateDir + "/ssd-monitor.log"
}

struct Volume: Sendable {
    var name = ""
    var mount: String?          // nil = nicht eingehängt
    var free: Int64?            // Bytes
}

struct SMART: Sendable {
    var serial = ""
    var health = "?"
    var crit = "?"
    var temp = -1
    var used = -1
    var spare = -1
    var unsafe = -1
    var media = -1
}

struct Drive: Sendable {
    var disk = ""               // z. B. disk6
    var model = ""
    var proto = ""              // USB, PCI-Express, Thunderbolt …
    var size: Int64 = 0
    var volumes: [Volume] = []
    var smart: SMART?           // nil = SMART nicht lesbar (z. B. USB)

    var label: String {
        let names = volumes.map(\.name).filter { !$0.isEmpty }
        return names.isEmpty ? model : names.joined(separator: ", ")
    }
}

// MARK: - Hilfsfunktionen (nur lesen)

func run(_ path: String, _ args: [String]) -> Data {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return Data() }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return data
}

func runText(_ path: String, _ args: [String]) -> String {
    String(decoding: run(path, args), as: UTF8.self)
}

func plist(_ args: [String]) -> [String: Any] {
    let data = run(Cfg.diskutil, args)
    return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] ?? [:]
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

func gb(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

func readSMART(_ disk: String) -> SMART? {
    let out = runText(Cfg.smartctl, ["-H", "-A", "-i", "/dev/" + disk])
    guard out.contains("SMART overall-health") else { return nil }
    var s = SMART()
    s.serial = val(out, "Serial Number:") ?? ""
    s.health = val(out, "SMART overall-health") ?? "?"
    s.crit   = val(out, "Critical Warning:") ?? "?"
    s.temp   = num(val(out, "Temperature:"))
    s.used   = num(val(out, "Percentage Used:"))
    s.spare  = num(val(out, "Available Spare:"))
    s.unsafe = num(val(out, "Unsafe Shutdowns:"))
    s.media  = num(val(out, "Media and Data Integrity Errors:"))
    return s
}

func volume(_ v: [String: Any]) -> Volume? {
    guard let name = v["VolumeName"] as? String, name != "EFI" else { return nil }
    var vol = Volume(name: name)
    if let m = v["MountPoint"] as? String, !m.isEmpty {
        vol.mount = m
        let url = URL(fileURLWithPath: m)
        if let r = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let free = r.volumeAvailableCapacityForImportantUsage {
            vol.free = free
        }
    }
    return vol
}

/// Alle externen physischen Laufwerke mit ihren Volumes (auch APFS-Container).
func scan() -> [Drive] {
    let physical = plist(["list", "-plist", "external", "physical"])["WholeDisks"] as? [String] ?? []
    let all = plist(["list", "-plist", "external"])["AllDisksAndPartitions"] as? [[String: Any]] ?? []

    return physical.map { disk in
        var d = Drive(disk: disk)
        // Eigenschaften über DiskArbitration lesen – öffnet das Gerät nicht
        // (diskutil info blockiert bei USB-Laufwerken, wenn aus der App aufgerufen).
        if let session = DASessionCreate(kCFAllocatorDefault),
           let da = DADiskCreateFromBSDName(kCFAllocatorDefault, session, disk),
           let desc = DADiskCopyDescription(da) as? [String: Any] {
            let model = desc[kDADiskDescriptionDeviceModelKey as String] as? String
            let media = desc[kDADiskDescriptionMediaNameKey as String] as? String
            d.model = (model ?? media ?? "?").trimmingCharacters(in: .whitespaces)
            d.proto = desc[kDADiskDescriptionDeviceProtocolKey as String] as? String ?? "?"
            d.size  = (desc[kDADiskDescriptionMediaSizeKey as String] as? NSNumber)?.int64Value ?? 0
        }

        for entry in all {
            let id = entry["DeviceIdentifier"] as? String ?? ""
            if id == disk {
                // Partitionen direkt auf dem Laufwerk (z. B. exFAT, HFS+)
                for p in entry["Partitions"] as? [[String: Any]] ?? [] {
                    if let v = volume(p) { d.volumes.append(v) }
                }
            } else if let stores = entry["APFSPhysicalStores"] as? [[String: Any]],
                      stores.contains(where: { ($0["DeviceIdentifier"] as? String ?? "").hasPrefix(disk + "s") }) {
                // APFS-Container, der auf diesem Laufwerk liegt
                for v in entry["APFSVolumes"] as? [[String: Any]] ?? [] {
                    if let v = volume(v) { d.volumes.append(v) }
                }
            }
        }
        // Über USB liefert macOS kein SMART – smartctl dort gar nicht erst aufrufen
        d.smart = d.proto == "USB" ? nil : readSMART(disk)
        return d
    }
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

// Unsafe Shutdowns je Seriennummer merken
func unsafePath(_ serial: String) -> String {
    Cfg.stateDir + "/unsafe_" + serial.filter { $0.isLetter || $0.isNumber }
}

func readUnsafeLast(_ serial: String) -> Int? {
    guard let s = try? String(contentsOfFile: unsafePath(serial), encoding: .utf8) else { return nil }
    let n = num(s)
    return n >= 0 ? n : nil
}

func writeUnsafeLast(_ serial: String, _ n: Int) {
    try? FileManager.default.createDirectory(atPath: Cfg.stateDir, withIntermediateDirectories: true)
    try? "\(n)\n".write(toFile: unsafePath(serial), atomically: true, encoding: .utf8)
}

/// Echte macOS-Mitteilung im Namen von „SSD-Monitor“ (Systemeinstellungen → Mitteilungen).
func notify(_ text: String) {
    let c = UNMutableNotificationContent()
    c.title = "SSD-Monitor"
    c.body = text
    c.sound = .default
    let r = UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil)
    UNUserNotificationCenter.current().add(r) { err in
        if let err { appendLog("Mitteilung fehlgeschlagen: \(err.localizedDescription) [app]") }
    }
}

// MARK: - App

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    var timer: Timer?
    var debounce: Timer?
    var generation = 0
    var lastAlert = ""
    var known: Set<String>?     // zuletzt gesehene Laufwerke (für Log)
    var daSession: DASession?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.title = "SSD …"
        // Erlaubnis für Mitteilungen (macOS fragt einmalig nach)
        let un = UNUserNotificationCenter.current()
        un.delegate = self
        un.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            if !ok { appendLog("Mitteilungen nicht erlaubt – bitte in Systemeinstellungen → Mitteilungen aktivieren [app]") }
        }
        refresh()
        timer = Timer.scheduledTimer(timeInterval: Cfg.interval, target: self,
                                     selector: #selector(refresh), userInfo: nil, repeats: true)
        // Anstecken / Auswerfen sofort erkennen
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            nc.addObserver(self, selector: #selector(volumesChanged), name: name, object: nil)
        }
        // Physisches An-/Abstecken erkennen – auch wenn kein Volume eingehängt ist
        // (z. B. Kabel abziehen nach dem Auswerfen). Nur Meldungen, liest nichts vom Gerät.
        if let s = DASessionCreate(kCFAllocatorDefault) {
            daSession = s
            let ctx = Unmanaged.passUnretained(self).toOpaque()
            let match = [kDADiskDescriptionMediaWholeKey as String: true] as CFDictionary
            let cb: DADiskAppearedCallback = { _, ctx in
                guard let ctx else { return }
                let me = Unmanaged<AppDelegate>.fromOpaque(ctx).takeUnretainedValue()
                MainActor.assumeIsolated { me.volumesChanged() }
            }
            DARegisterDiskAppearedCallback(s, match, cb, ctx)
            DARegisterDiskDisappearedCallback(s, match, cb, ctx)
            DASessionScheduleWithRunLoop(s, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        }
    }

    /// Mehrere Volumes melden sich kurz nacheinander → 3 s warten, dann einmal prüfen.
    @objc func volumesChanged() {
        debounce?.invalidate()
        debounce = Timer.scheduledTimer(timeInterval: 3, target: self,
                                        selector: #selector(refresh), userInfo: nil, repeats: false)
    }

    @objc func refresh() {
        generation += 1
        let gen = generation
        Task {
            let drives = await Task.detached { scan() }.value
            if gen == self.generation { self.update(drives) }   // veraltete Ergebnisse verwerfen
        }
    }

    func info(_ menu: NSMenu, _ text: String, indent: Int = 0) {
        let m = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        m.indentationLevel = indent
        menu.addItem(m)
    }

    func header(_ menu: NSMenu, _ text: String) {
        let m = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        m.attributedTitle = NSAttributedString(string: text,
            attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)])
        menu.addItem(m)
    }

    func alarms(for d: Drive) -> [String] {
        guard let s = d.smart else { return [] }
        var a: [String] = []
        if s.health != "PASSED"     { a.append("Health: \(s.health)") }
        if s.crit != "0x00"         { a.append("Critical Warning: \(s.crit)") }
        if s.media > 0              { a.append("Datenfehler: \(s.media)") }
        if s.temp >= Cfg.maxTemp    { a.append("Temperatur: \(s.temp) °C") }
        if s.used >= Cfg.maxUsed    { a.append("Verschleiß: \(s.used) %") }
        if !s.serial.isEmpty, s.unsafe >= 0 {
            if let last = readUnsafeLast(s.serial), s.unsafe > last {
                a.append("Neuer Unsafe Shutdown (\(last) → \(s.unsafe))")
            }
            writeUnsafeLast(s.serial, s.unsafe)
        }
        return a.map { "\(d.label): \($0)" }
    }

    func update(_ drives: [Drive]) {
        let menu = NSMenu()
        var allAlarms: [String] = []

        // An- und Abstecken ins Log schreiben
        let ids = Set(drives.map { "\($0.label) (\($0.model))" })
        if let known {
            for x in ids.subtracting(known) { appendLog("VERBUNDEN: \(x) [app]") }
            for x in known.subtracting(ids) { appendLog("GETRENNT: \(x) [app]") }
        }
        known = ids

        if drives.isEmpty {
            info(menu, "Keine externen Laufwerke verbunden")
        }

        for (i, d) in drives.enumerated() {
            if i > 0 { menu.addItem(.separator()) }
            let a = alarms(for: d)
            allAlarms += a

            let dot: String
            if let s = d.smart {
                dot = !a.isEmpty ? "🔴" : (s.temp >= Cfg.warnTemp ? "🟡" : "🟢")
            } else {
                dot = "⚪️"
            }
            header(menu, "\(dot) \(d.label)")
            info(menu, "\(d.model) · \(gb(d.size)) · \(d.proto) · \(d.disk)", indent: 1)

            for v in d.volumes {
                if v.mount == nil {
                    info(menu, "\(v.name): nicht eingehängt", indent: 1)
                } else if let free = v.free {
                    info(menu, "\(v.name): \(gb(free)) frei", indent: 1)
                }
            }

            if let s = d.smart {
                info(menu, "Health: \(s.health) · \(s.temp) °C", indent: 1)
                info(menu, "Verschleiß: \(s.used) % · Reserve: \(s.spare) %", indent: 1)
                info(menu, "Unsafe Shutdowns: \(s.unsafe) · Datenfehler: \(s.media)", indent: 1)
                appendLog("\(d.disk) \(d.label) health=\(s.health) temp=\(s.temp)C used=\(s.used)% unsafe=\(s.unsafe) media=\(s.media)"
                          + (a.isEmpty ? "" : " ALARM: " + a.joined(separator: ", ")) + " [app]")
            } else {
                info(menu, d.proto == "USB" ? "SMART über USB nicht verfügbar"
                                            : "SMART nicht verfügbar", indent: 1)
            }
            for x in a { info(menu, "⚠️ " + x, indent: 1) }
        }

        // Menüleiste: schlechtester Zustand + höchste Temperatur
        let temps = drives.compactMap { $0.smart?.temp }.filter { $0 >= 0 }
        if let maxT = temps.max() {
            let dot = !allAlarms.isEmpty ? "🔴" : (maxT >= Cfg.warnTemp ? "🟡" : "🟢")
            item.button?.title = "\(dot) \(maxT)°"
        } else {
            item.button?.title = allAlarms.isEmpty ? "⚪️ SSD" : "🔴 SSD"
        }

        let df = DateFormatter(); df.dateFormat = "HH:mm"
        menu.addItem(.separator())
        info(menu, "Letzte Prüfung: \(df.string(from: Date()))")

        let now = NSMenuItem(title: "Jetzt prüfen", action: #selector(refresh), keyEquivalent: "r")
        now.target = self
        menu.addItem(now)

        let test = NSMenuItem(title: "Test-Mitteilung senden", action: #selector(testNotify), keyEquivalent: "")
        test.target = self
        menu.addItem(test)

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
        let key = allAlarms.joined(separator: ", ")
        if !allAlarms.isEmpty && key != lastAlert { notify(key) }
        lastAlert = key
    }

    @objc func testNotify() {
        notify("Test: Mitteilungen funktionieren.")
    }

    /// Mitteilungen auch anzeigen, wenn die App gerade „aktiv“ ist
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        [.banner, .sound]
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

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
