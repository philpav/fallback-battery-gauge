#!/system/bin/sh
# Startet die Akkuanzeige nach dem Booten. Quelle der Skripte ist das Modul.
MODDIR=${0%/*}
DIR="${AKKU_DIR:-/data/local/tmp/akkuanzeige}"
until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 5; done
sleep "${BOOT_DELAY:-20}"
mkdir -p "$DIR"
for f in akku_lib.sh saver_lib.sh akkuanzeige.sh start.sh stop.sh guard.sh; do
  cmp -s "$MODDIR/files/$f" "$DIR/$f" || cp "$MODDIR/files/$f" "$DIR/$f"
done
# Beim Booten kann keine Anzeige laufen: alte PID-Datei könnte eine inzwischen fremde PID enthalten.
rm -f "$DIR/pid"
# Ladegrenze: nach dem Start nie angehalten beginnen
. "$DIR/akku_lib.sh"
Q="${AKKU_SYSROOT:-/sys}/class/qcom-battery"
limit_reset "$(limit_backend "$Q")" "$Q"
# Sparstufe: Reste von vor dem Neustart zurücknehmen (v9). Der Prozessor ist nach dem Booten ohnehin frei, die
# Abschaltzeit, der Energiesparmodus und der Extrem-Modus nicht.
# shellcheck disable=SC2034  # gelesen in saver_lib.sh
SAVER_STATE="$DIR/saver.state"
. "$DIR/saver_lib.sh"
saver_reset
sh "$DIR/start.sh" > "$DIR/service.out" 2>&1
