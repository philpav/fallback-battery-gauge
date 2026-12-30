#!/system/bin/sh
# Läuft nach dem Entfernen beim nächsten Booten (post-fs-data), bevor Android bereit ist: Hier gibt es weder settings
# noch cmd. Die Anzeige läuft nicht mehr; eine Sparstufe hat sie schon beim Vormerken zum Entfernen zurückgenommen.
# Steht in der Zustandsdatei trotzdem noch etwas, räumt ein einmaliges Skript nach dem Start auf und löscht sich dann.
D="${AKKU_DIR:-/data/local/tmp/akkuanzeige}"
Q="${AKKU_SYSROOT:-/sys}/class/qcom-battery"
[ -f "$D/akku_lib.sh" ] || exit 0
. "$D/akku_lib.sh"
limit_reset "$(limit_backend "$Q")" "$Q"
rm -f "$D/pid"
# Ruhiges Laden (v11): Ohne die App könnte es niemand mehr einschalten. Ohne Schalter gilt an, das ist der geschützte Zustand.
rm -f "$GENTLE_DIR/schalter" 2>/dev/null
[ -f "$D/saver_lib.sh" ] || exit 0
SAVER_STATE="$D/saver.state"
. "$D/saver_lib.sh"
if saver_dirty; then cleanup_write "$D"; else rm -f "$SAVER_STATE" "$SAVER_CLEAN"; fi
