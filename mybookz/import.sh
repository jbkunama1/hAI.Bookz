#!/usr/bin/env bash
# hAI.Bookz – Import der Bücherliste in mybibli über die Weboberfläche.
# Läuft auf dem Docker-Host. Braucht nur bash, curl, sed, awk.
#
# Aufruf:
#   ./import.sh --hilfe
#   ./import.sh --dry-run            # zeigt nur, was passieren würde
#   ./import.sh --standorte          # legt Regale und Bretter an (L-Codes)
#   ./import.sh --test 3             # importiert die ersten 3 Bücher
#   ./import.sh                      # importiert alle noch offenen Bücher
#
# Passwort: eine Zeile in $PWFILE (chmod 600). Wird nie ausgegeben.
set -euo pipefail

BASE="${MYBIBLI_URL:-http://127.0.0.1:8007}"
USER_NAME="${MYBIBLI_USER:-import-bot}"
PWFILE="${PWFILE:-/opt/hai-bookz/import-bot.pw}"
DIR="$(cd "$(dirname "$0")" && pwd)"
LISTE="$DIR/import-pruefliste.csv"
ORTE="$DIR/import-standorte.csv"
STATE="${STATE_DIR:-/opt/hai-bookz/import}"
DONE="$STATE/erledigt.txt"
LOG="$STATE/import.log"
JAR="$(mktemp)"; trap 'rm -f "$JAR"' EXIT
PAUSE="${PAUSE:-1.5}"   # Sekunden zwischen Büchern (Metadaten-Abruf läuft im Hintergrund)

MODUS=alle; LIMIT=0; DRY=0
while [ $# -gt 0 ]; do
case "$1" in
  --hilfe|-h) sed -n 2,12p "$0"; exit 0;;
  --dry-run) DRY=1;;
  --standorte) MODUS=standorte;;
  --test) LIMIT="${2:?Anzahl fehlt}"; shift;;
  "") ;;
  *) echo "Unbekannte Option: $1"; exit 2;;
esac; shift; done

mkdir -p "$STATE"; touch "$DONE"
log(){ printf '%s %s\n' "$(date '+%F %T')" "$*" | tee -a "$LOG"; }

CSRF=""
csrf_from(){ sed -n 's/.*name="csrf-token" content="\([^"]*\)".*/\1/p' | head -1; }
get(){ curl -s -b "$JAR" -c "$JAR" "$BASE$1"; }
post(){ # post <pfad> <feld=wert>...
  local p="$1"; shift; local args=()
  for kv in "$@"; do args+=(--data-urlencode "$kv"); done
  curl -s -b "$JAR" -c "$JAR" -H "X-CSRF-Token: $CSRF" -H "HX-Request: true" \
       -w '\n%{http_code}' "${args[@]}" "$BASE$p"
}
status_of(){ tail -n1 <<<"$1"; }

login(){
  [ -r "$PWFILE" ] || { echo "Passwortdatei $PWFILE fehlt oder ist nicht lesbar."; exit 1; }
  CSRF="$(get /login | csrf_from)"
  local pw; pw="$(head -n1 "$PWFILE" | tr -d '\r\n')"
  local code
  code=$(curl -s -o /dev/null -w '%{http_code}' -b "$JAR" -c "$JAR" \
    --data-urlencode "username=$USER_NAME" --data-urlencode "password@-" \
    --data-urlencode "_csrf_token=$CSRF" "$BASE/login" < <(printf "%s" "$pw"))
  unset pw
  CSRF="$(get /catalog | csrf_from)"
  [ -n "$CSRF" ] && grep -q "$USER_NAME\|logout" <(get /catalog) \
    || { log "Anmeldung fehlgeschlagen (HTTP $code)"; exit 1; }
  log "Angemeldet als $USER_NAME"
}

genre_id(){ echo "${GENRE_ID:-1}"; }  # Genre-ID für manuelle Titel; beim Testlauf prüfen

standorte(){
  local typ eltern pid
  declare -A ID
  while IFS=';' read -r lc key name par; do
    [ "$lc" = lcode ] && continue
    if [ -z "$par" ]; then typ="${TYP_MOEBEL:-Möbel}"; pid=""; else typ="${TYP_BRETT:-Regalboden}"; pid="${ID[$par]:-}"; fi
    if [ $DRY = 1 ]; then log "DRY Standort $lc $name ($typ, Eltern ${par:--})"; continue; fi
    r=$(post /locations "name=$name" "node_type=$typ" "label=$lc" "parent_id=$pid")
    log "Standort $lc $name → HTTP $(status_of "$r")"
    ID[$key]=$(get /locations | grep -o "/locations/[0-9]\+/edit[^>]*>[^<]*" | grep -F "$name" \
               | head -1 | grep -o '[0-9]\+' | head -1 || true)
    [ -n "${ID[$key]}" ] || ID[$key]=$(get /locations | tr '\n' ' ' | grep -o "data-id=\"[0-9]*\"[^<]*$lc" | grep -o '[0-9]\+' | head -1 || true)
  done < "$ORTE"
}

buch(){ # buch <id> <lcode> <vcode> <autor> <titel> <isbn> <modus>
  local id="$1" lc="$2" vc="$3" au="$4" ti="$5" isbn="$6" mod="$7" r
  if [ $DRY = 1 ]; then log "DRY $id $vc $lc [$mod] ${isbn:-–} | $au – ${ti:-?}"; return; fi
  if [ "$mod" = isbn ]; then
    r=$(post /catalog/scan "code=$isbn"); log "$id ISBN $isbn → HTTP $(status_of "$r")"
  else
    local t="${ti:-Unbekannt ($id)}"
    r=$(post /catalog/title "title=$t" "media_type=book" "genre_id=$GENRE" "language=de" \
         "statement_of_responsibility=$au" "general_note=Import $id; ISBN-Vorschlag: ${isbn:-keiner}")
    log "$id Titel manuell \"$t\" → HTTP $(status_of "$r")"
  fi
  sleep "$PAUSE"
  r=$(post /catalog/scan "code=$vc" "confirmed=true"); log "$id Exemplar $vc → HTTP $(status_of "$r")"
  r=$(post /catalog/scan "code=$lc"); log "$id Standort $lc → HTTP $(status_of "$r")"
  echo "$id" >> "$DONE"
}

[ $DRY = 1 ] || login
if [ "$MODUS" = standorte ]; then standorte; exit 0; fi
[ $DRY = 1 ] && GENRE=1 || GENRE="$(genre_id)"
n=0
while IFS=';' read -r id br pos lc vc au ti st isbn dt jahr sich mod; do
  [ "$id" = id ] && continue
  grep -qx "$id" "$DONE" && continue
  buch "$id" "$lc" "$vc" "$au" "$ti" "$isbn" "$mod"
  n=$((n+1)); [ "$LIMIT" -gt 0 ] && [ $n -ge "$LIMIT" ] && break
done < "$LISTE"
log "Fertig: $n Bücher in diesem Lauf."
