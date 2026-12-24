#!/usr/bin/env bash
set -Eeuo pipefail

# Full launcher for Waydroid-Web.
# Run this from the labwc (Touch Fix) desktop session.

readonly ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/waydroid-web"
readonly LOG_DIR="$STATE_DIR/logs"
readonly PID_DIR="$STATE_DIR/pids"
readonly VNC_DISPLAY="${WAYDROID_WEB_OUTPUT:-NOOP-Waydroid}"
readonly VNC_ADDRESS="${WAYDROID_WEB_VNC_ADDRESS:-127.0.0.1}"
readonly VNC_PORT="${WAYDROID_WEB_VNC_PORT:-5900}"
readonly WEBSOCKIFY_PORT="${WAYDROID_WEB_WS_PORT:-6080}"
readonly API_PORT="${WAYDROID_WEB_API_PORT:-8000}"
readonly VIRTUAL_WIDTH="${WAYDROID_WEB_WIDTH:-1920}"
readonly VIRTUAL_HEIGHT="${WAYDROID_WEB_HEIGHT:-1080}"
readonly VIRTUAL_X="${WAYDROID_WEB_X:-2560}"
readonly VIRTUAL_Y="${WAYDROID_WEB_Y:-0}"
readonly RETURN_OUTPUT="${WAYDROID_WEB_RETURN_OUTPUT:-HDMI-A-1}"

mkdir -p "$LOG_DIR" "$PID_DIR"

usage() {
  cat <<EOF
Usage: $0 {start|start-services|stop|restart|status}

  start           Monitor, Waydroid und Webdienste starten
  start-services  Nur WayVNC, websockify und FastAPI starten
  stop            Nur die drei Webdienste stoppen
  restart         Vollständigen Start erneut ausführen
  status          Status von Monitor, Waydroid und Webdiensten anzeigen

Optionale Umgebungsvariablen:
  WAYDROID_WEB_OUTPUT             NOOP-Waydroid
  WAYDROID_WEB_WIDTH              1920
  WAYDROID_WEB_HEIGHT             1080
  WAYDROID_WEB_X                  2560
  WAYDROID_WEB_Y                  0
  WAYDROID_WEB_RETURN_OUTPUT      HDMI-A-1
EOF
}

is_running() {
  local name="$1" pid
  [[ -f "$PID_DIR/$name.pid" ]] || return 1
  read -r pid < "$PID_DIR/$name.pid"
  [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null
}

start_service() {
  local name="$1"; shift
  if is_running "$name"; then
    echo "$name läuft bereits (PID $(cat "$PID_DIR/$name.pid"))."
    return 0
  fi
  rm -f "$PID_DIR/$name.pid"
  echo "Starte $name ..."
  setsid nohup "$@" >"$LOG_DIR/$name.log" 2>&1 < /dev/null &
  echo "$!" > "$PID_DIR/$name.pid"
  sleep 1
  if is_running "$name"; then
    echo "$name gestartet (PID $(cat "$PID_DIR/$name.pid"))."
  else
    echo "FEHLER: $name konnte nicht gestartet werden. Log: $LOG_DIR/$name.log" >&2
    rm -f "$PID_DIR/$name.pid"
    return 1
  fi
}

stop_service() {
  local name="$1" pid
  if ! is_running "$name"; then
    echo "$name läuft nicht."
    rm -f "$PID_DIR/$name.pid"
    return 0
  fi
  pid="$(cat "$PID_DIR/$name.pid")"
  echo "Stoppe $name (PID $pid) ..."
  kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null || true
  for _ in {1..30}; do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.2
  done
  kill -KILL -- "-$pid" 2>/dev/null || true
  rm -f "$PID_DIR/$name.pid"
}

output_exists() {
  wlr-randr 2>/dev/null | grep -Eq "^$VNC_DISPLAY([[:space:]]|$)"
}

press_labwc_shortcut() {
  local key="$1"
  wtype -M logo -M shift -k "$key" -m shift -m logo
}

configure_labwc() {
  command -v wlr-randr >/dev/null || { echo "FEHLER: wlr-randr fehlt." >&2; return 1; }
  command -v wtype >/dev/null || {
    echo "FEHLER: wtype fehlt. Installiere es mit: sudo apt install wtype" >&2
    return 1
  }
  command -v wlrctl >/dev/null || {
    echo "FEHLER: wlrctl fehlt. Installiere es mit: sudo apt install wlrctl" >&2
    return 1
  }
  command -v python3 >/dev/null || { echo "FEHLER: python3 fehlt." >&2; return 1; }

  if ! pgrep -u "$(id -u)" -x labwc >/dev/null 2>&1; then
    echo "FEHLER: Keine laufende labwc-Sitzung gefunden." >&2
    echo "Bitte dieses Skript innerhalb der grafischen labwc-Sitzung starten." >&2
    return 1
  fi

  echo "Richte labwc-Tastenkombinationen ein ..."
  WAYDROID_WEB_OUTPUT="$VNC_DISPLAY" WAYDROID_WEB_RETURN_OUTPUT="$RETURN_OUTPUT" \
    bash "$ROOT_DIR/scripts/configure-labwc-waydroid.sh"
}

prepare_virtual_display() {
  # Call only after Waydroid's session has been started. On this setup the
  # NOOP-Waydroid output may not be exposed until the Waydroid session exists.
  if ! output_exists; then
    echo "Erzeuge virtuellen Monitor $VNC_DISPLAY ..."
    press_labwc_shortcut F12
    for _ in {1..100}; do
      output_exists && break
      sleep 0.1
    done
  fi

  if ! output_exists; then
    echo "FEHLER: Virtueller Monitor $VNC_DISPLAY ist nicht verfügbar." >&2
    echo "Waydroid-Status:" >&2
    waydroid status >&2 || true
    echo "Verfügbare Ausgänge:" >&2
    wlr-randr >&2 || true
    return 1
  fi

  echo "Konfiguriere virtuellen Monitor: ${VIRTUAL_WIDTH}x${VIRTUAL_HEIGHT} bei ${VIRTUAL_X},${VIRTUAL_Y} ..."
  wlr-randr --output "$VNC_DISPLAY" --on \
    --custom-mode "${VIRTUAL_WIDTH}x${VIRTUAL_HEIGHT}" \
    --pos "${VIRTUAL_X},${VIRTUAL_Y}"

  echo "Fokussiere virtuellen Monitor ..."
  press_labwc_shortcut F11
  sleep 0.5
}

waydroid_state() {
  waydroid status 2>&1 || true
}

start_waydroid() {
  command -v waydroid >/dev/null || { echo "FEHLER: waydroid fehlt." >&2; return 1; }

  local status
  status="$(waydroid_state)"

  if ! grep -Eq 'Container:[[:space:]]*RUNNING' <<<"$status"; then
    echo "Starte Waydroid-Container ..."
    sudo waydroid container start
  else
    echo "Waydroid-Container läuft bereits."
  fi

  status="$(waydroid_state)"
  if ! grep -Eq 'Session:[[:space:]]*RUNNING' <<<"$status"; then
    echo "Starte Waydroid-Sitzung ..."
    nohup waydroid session start >"$LOG_DIR/waydroid-session.log" 2>&1 < /dev/null &
    local ready=0
    for _ in {1..120}; do
      status="$(waydroid_state)"
      if grep -Eq 'Session:[[:space:]]*RUNNING' <<<"$status"; then
        ready=1
        break
      fi
      sleep 0.5
    done
    if (( ! ready )); then
      echo "FEHLER: Waydroid-Sitzung wurde nicht bereit. Log: $LOG_DIR/waydroid-session.log" >&2
      printf '%s\\n' "$status" >&2
      return 1
    fi
  else
    echo "Waydroid-Sitzung läuft bereits."
  fi
}

start_waydroid_ui() {
  echo "Öffne Waydroid auf dem fokussierten virtuellen Monitor ..."
  nohup waydroid show-full-ui >>"$LOG_DIR/waydroid-ui.log" 2>&1 < /dev/null &

  # Wait for the Waydroid toplevel to appear before applying window states.
  local window_ready=0
  for _ in {1..60}; do
    if wlrctl toplevel find state:active >/dev/null 2>&1; then
      window_ready=1
      break
    fi
    sleep 0.25
  done
  if (( ! window_ready )); then
    echo "FEHLER: Kein aktives Wayland-Fenster nach dem Waydroid-Start gefunden." >&2
    echo "Waydroid-UI-Log: $LOG_DIR/waydroid-ui.log" >&2
    return 1
  fi

  wlrctl toplevel fullscreen state:active
  sleep 0.5
  press_labwc_shortcut F8
  sleep 0.5

  if wlr-randr 2>/dev/null | grep -Eq "^$RETURN_OUTPUT([[:space:]]|$)"; then
    press_labwc_shortcut F9
  fi
}

wait_for_vnc_output() {
  echo "Warte auf Waydroid-Ausgabe $VNC_DISPLAY ..."
  for _ in {1..100}; do
    output_exists && return 0
    sleep 0.1
  done

  echo "FEHLER: $VNC_DISPLAY ist nicht vorhanden. WayVNC wird nicht gestartet." >&2
  echo "Waydroid-Status:" >&2
  waydroid status >&2 || true
  echo "Verfügbare Ausgänge:" >&2
  wlr-randr >&2 || true
  return 1
}

start_services() {
  cd "$ROOT_DIR"
  command -v wayvnc >/dev/null || { echo "wayvnc fehlt." >&2; return 1; }
  command -v websockify >/dev/null || { echo "websockify fehlt." >&2; return 1; }
  command -v uv >/dev/null || { echo "uv fehlt." >&2; return 1; }
  wait_for_vnc_output

  start_service wayvnc wayvnc -v -o "$VNC_DISPLAY" "$VNC_ADDRESS" "$VNC_PORT"
  start_service websockify websockify --verbose "$WEBSOCKIFY_PORT" "$VNC_ADDRESS:$VNC_PORT"
  start_service api uv run uvicorn main:app --host 0.0.0.0 --port "$API_PORT" --log-level info
  echo
  echo "Waydroid-Web gestartet."
  echo "Weboberfläche: http://$(hostname -I | awk '{print $1}'):$API_PORT"
  echo "Logs: $LOG_DIR"
}

start_all() {
  configure_labwc
  start_waydroid
  prepare_virtual_display
  start_waydroid_ui
  wait_for_vnc_output
  start_services
}

stop_all() {
  stop_service api
  stop_service websockify
  stop_service wayvnc
  echo "Webdienste gestoppt. Waydroid und der virtuelle Monitor bleiben aktiv."
}

status_all() {
  if output_exists; then
    echo "[läuft] virtueller Monitor $VNC_DISPLAY"
  else
    echo "[aus]   virtueller Monitor $VNC_DISPLAY"
  fi

  if command -v waydroid >/dev/null 2>&1; then
    waydroid_state
  else
    echo "waydroid nicht gefunden."
  fi

  for name in wayvnc websockify api; do
    if is_running "$name"; then
      echo "[läuft] $name (PID $(cat "$PID_DIR/$name.pid"))"
    else
      echo "[aus]   $name"
    fi
  done
  echo "Logs: $LOG_DIR"
}

case "${1:-}" in
  start) start_all ;;
  start-services) start_services ;;
  stop) stop_all ;;
  restart) stop_all; start_all ;;
  status) status_all ;;
  *) usage >&2; exit 2 ;;
esac
