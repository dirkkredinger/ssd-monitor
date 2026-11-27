# SSD-Monitor

Kleine macOS-Menüleisten-App (plus CLI-Script) zur Überwachung einer NVMe-SSD,
z. B. im UGREEN-Dock für den Mac mini. Liest **nur** SMART-Werte über `smartctl` –
verändert nichts an der SSD.

## Funktionen
- Menüleiste: 🟢 / 🟡 (≥ 60 °C) / 🔴 (Alarm) + Temperatur
- Werte: Health, Temperatur, Verschleiß, Reserve, Unsafe Shutdowns, Datenfehler
- Prüfung alle 15 Minuten, Mitteilung bei Alarm (einmal pro Problem)
- Log: `~/Library/Application Support/ssd-monitor/ssd-monitor.log`
- Option „Beim Login starten“

## Voraussetzungen
- macOS 13+, Apple Silicon
- Homebrew + `brew install smartmontools`
- Command Line Tools (`xcode-select --install`), Xcode nicht nötig

## Konfiguration
Seriennummer der SSD in `main.swift` (`Cfg.serial`) bzw. `ssd-monitor.sh` (`SERIAL`) eintragen.
Ermitteln mit: `smartctl -i diskN`

## Bauen
```
./build.sh
```
Erzeugt `~/Applications/SSD-Monitor.app` (ad-hoc signiert) und startet sie.

## CLI-Script
```
./ssd-monitor.sh test
```

## Hinweis
Unter macOS sind NVMe-Selbsttests (`smartctl -t`) nicht verfügbar – der Apple-Treiber erlaubt nur das Auslesen.
