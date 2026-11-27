# SSD-Monitor – Projektkontext für Claude Code

## Worum es geht
Mac mini (Apple Silicon, macOS 27) mit UGREEN-Dock für den Mac mini, darin eine
1-TB-NVMe-SSD **DIGIERA LNV480T01** (No-Name-Marke, Firmware H241106a).
Ziel: SSD überwachen und optimal in macOS einbinden.

## Fakten zur SSD (Stand 27.11.2026)
- Anbindung: `Protocol: PCI-Express` (USB4/Thunderbolt-Tunnel, keine USB-Brücke) → SMART nativ lesbar
- Volume: `ssd_dock`, APFS, leer; Gerät war `disk6` (Nummer kann sich nach Neustart ändern!)
- Zweite externe SSD vorhanden: `ssd_extern`, 256 GB, APFS, leer (war `disk4`) – nicht anfassen
- SMART neu: Health PASSED, 0 % Verschleiß, 47–49 °C idle, 2 Unsafe Shutdowns (Einbau)
- Warnschwelle des Herstellers 100 °C (unrealistisch hoch) → eigene Schwelle 70 °C
- NVMe-Selbsttest (`smartctl -t`) unter macOS nicht möglich (Apple-Treiber blockt Admin-Cmd 0x14)

## Dateien
- `ssd-monitor.sh` – CLI-Script (zsh), auf dem Mac getestet ✅, liegt auch in `~/bin/`
- `main.swift` – Menüleisten-App (AppKit, ohne Xcode-Projekt), gebaut und läuft ✅;
  erkennt alle externen Laufwerke automatisch (DiskArbitration + `diskutil list`, KEIN
  `diskutil info` – blockiert bei USB aus der App heraus), SMART nur bei Nicht-USB
- `build.sh` – baut mit `swiftc` nach `~/Applications/SSD-Monitor.app`, ad-hoc signiert
- Log beider Varianten: `~/Library/Application Support/ssd-monitor/ssd-monitor.log`

## Offene Schritte
1. ✅ App gebaut und getestet: Menü, „Beim Login starten“, An-/Abstecken,
   Mitteilungen über `UserNotifications` (erlaubt, Test-Mitteilung kam an)
2. launchd-Job für das Script ist NICHT eingerichtet – die App übernimmt die regelmäßige Prüfung
3. ✅ App ohne Seriennummer; nur `ssd-monitor.sh` hat sie noch fest drin (vor Veröffentlichung)
4. SSD optimal nutzen:
   - ✅ 27.11.2026: World of Warcraft (128 GB) nach `/Volumes/ssd_dock/Spiele/` verschoben,
     Symlink `/Applications/World of Warcraft` → dort (für CurseForge + Azeroth-Tagebuch,
     das den Pfad fest eingebaut hat). Original liegt im Papierkorb (Dirk leert selbst).
   - ✅ Steam: Bibliothek `/Volumes/ssd_dock/SteamLibrary` (Standard), Valheim dorthin verschoben
   - ✅ App Store: „Große Apps (> 1 GB) auf separates Laufwerk“ → ssd_dock aktiviert
     (gilt für alle neuen großen Apps, nicht nur Spiele; Pro Tour Golf 4 GB bleibt intern)
   - entscheiden, was auf die SSD kommt (z. B. Fotos/RAW der Astrofotografie, Downloads, VMs,
     große Bibliotheken) – System und Benutzerordner NICHT auslagern
   - Energieeinstellungen prüfen (Ruhezustand von Festplatten), Unsafe Shutdowns beobachten
5. Backup: entschieden – KEIN Time Machine für ssd_dock (bleibt ausgeschlossen); Wichtiges
   sichert Dirk selbst per Resilio auf die DiskStation. Spiele brauchen kein Backup.

## Wichtige Wünsche des Nutzers (Dirk)
- Kommunikation auf Deutsch, kurz und übersichtlich (ADHS-tauglich)
- Immer nur EIN Schritt, dann auf sein OK warten
- Ideen kritisch prüfen, ehrlicher Realitätscheck mit Verbesserungsvorschlag
- Nichts tun, was das lokale Netzwerk stört
- Niemals Daten löschen oder formatieren (lokal, NAS, Cloud) ohne ausdrückliche Rückfrage;
  vor jedem schreibenden disk-Befehl den Volume-Namen prüfen
