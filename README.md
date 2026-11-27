# SSD-Monitor

Kleine macOS-Menüleisten-App (plus CLI-Script) zur Überwachung externer SSDs,
z. B. einer NVMe-SSD im UGREEN-Dock für den Mac mini. Liest **nur** Werte über
`smartctl` und DiskArbitration – verändert nichts an den Laufwerken.

## Funktionen
- Erkennt **alle externen Laufwerke automatisch**, auch direkt beim Anstecken/Auswerfen
- Menüleiste: 🟢 / 🟡 (≥ 60 °C) / 🔴 (Alarm) + höchste Temperatur aller SSDs
- Je Laufwerk: Volumes, freier Speicher, Modell, Größe, Anschluss
- SMART (nur bei PCIe/Thunderbolt/USB4): Health, Temperatur, Verschleiß, Reserve,
  Unsafe Shutdowns, Datenfehler. Über USB-Adapter gibt macOS kein SMART weiter (⚪️).
- Prüfung alle 15 Minuten, Mitteilung bei Alarm (einmal pro Problem), „Test-Mitteilung senden“ im Menü
- Log: `~/Library/Application Support/ssd-monitor/ssd-monitor.log`
- Option „Beim Login starten“

## Voraussetzungen
- macOS 13+, Apple Silicon
- Homebrew + `brew install smartmontools`
- Command Line Tools (`xcode-select --install`), Xcode nicht nötig

## Konfiguration
Die App braucht keine Konfiguration. Nur das CLI-Script prüft eine feste SSD:
Seriennummer in `ssd-monitor.sh` (`SERIAL`) eintragen, ermitteln mit `smartctl -i diskN`.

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

---
Entwickelt mit Unterstützung von Claude (Anthropic).
