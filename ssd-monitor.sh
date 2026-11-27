#!/bin/zsh
# SSD-Monitor fuer ssd_dock - liest nur, veraendert nichts an der SSD
SMARTCTL=/opt/homebrew/bin/smartctl
SERIAL="00AA260500201544"
MAXTEMP=70
STATE="$HOME/Library/Application Support/ssd-monitor"
LOG="$STATE/ssd-monitor.log"
mkdir -p "$STATE"
notify() { osascript -e "display notification \"$1\" with title \"SSD-Monitor\" sound name \"Basso\""; }
DISK=""
for d in $(diskutil list external physical | awk '/^\/dev\/disk/{print $1}'); do
  if $SMARTCTL -i "$d" 2>/dev/null | grep -q "$SERIAL"; then DISK=$d; break; fi
done
if [[ -z $DISK ]]; then
  echo "$(date '+%F %T') FEHLER: SSD nicht gefunden" >> "$LOG"
  notify "ssd_dock nicht gefunden!"
  exit 0
fi
OUT=$($SMARTCTL -H -A "$DISK")
HEALTH=$(echo "$OUT" | awk -F': *' '/overall-health/{print $2}')
CRIT=$(echo "$OUT"   | awk '/^Critical Warning/{print $NF}')
TEMP=$(echo "$OUT"   | awk '/^Temperature:/{print $(NF-1)}')
USED=$(echo "$OUT"   | awk '/Percentage Used/{gsub(/%/,"",$NF); print $NF}')
UNSAFE=$(echo "$OUT" | awk '/Unsafe Shutdowns/{gsub(/\./,"",$NF); print $NF}')
MEDIA=$(echo "$OUT"  | awk '/Media and Data Integrity/{gsub(/\./,"",$NF); print $NF}')
PREV=$(cat "$STATE/unsafe_last" 2>/dev/null || echo "$UNSAFE")
MSG=""
[[ $HEALTH != PASSED ]] && MSG+="Health: $HEALTH. "
[[ $CRIT != 0x00 ]]     && MSG+="Critical Warning: $CRIT. "
(( MEDIA > 0 ))         && MSG+="Datenfehler: $MEDIA. "
(( TEMP >= MAXTEMP ))   && MSG+="Temperatur: ${TEMP}°C. "
(( USED >= 80 ))        && MSG+="Verschleiss: ${USED}%. "
(( UNSAFE > PREV ))     && MSG+="Neuer Unsafe Shutdown ($PREV -> $UNSAFE). "
echo "$UNSAFE" > "$STATE/unsafe_last"
echo "$(date '+%F %T') $DISK health=$HEALTH temp=${TEMP}C used=${USED}% unsafe=$UNSAFE media=$MEDIA ${MSG:+ALARM: $MSG}" >> "$LOG"
[[ -n $MSG ]] && notify "$MSG"
[[ $1 == test ]] && notify "Test ok – ${TEMP}°C, Health $HEALTH"
exit 0
