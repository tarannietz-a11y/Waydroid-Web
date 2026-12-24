#!/usr/bin/env bash
set -Eeuo pipefail

# Start/stop/status for the three Waydroid-Web services.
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

mkdir -p "$LOG_DIR" "$PID_DIR"

usage() {
  echo "Usage: $0 {start|stop|restart|status}"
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

start_all() {
  cd "$ROOT_DIR"
  command -v wayvnc >/dev/null || { echo "wayvnc fehlt." >&2; return 1; }
  command -v websockify >/dev/null || { echo "websockify fehlt." >&2; return 1; }
  command -v uv >/dev/null || { echo "uv fehlt." >&2; return 1; }

  start_service wayvnc wayvnc -v -o "$VNC_DISPLAY" "$VNC_ADDRESS" "$VNC_PORT"
  start_service websockify websockify --verbose "$WEBSOCKIFY_PORT" "$VNC_ADDRESS:$VNC_PORT"
  start_service api uv run uvicorn main:app --host 0.0.0.0 --port "$API_PORT" --log-level info
  echo
  echo "Waydroid-Web gestartet."
  echo "Weboberfläche: http://$(hostname -I | awk '{print $1}'):$API_PORT"
  echo "Logs: $LOG_DIR"
}

stop_all() {
  stop_service api
  stop_service websockify
  stop_service wayvnc
  echo "Waydroid-Web gestoppt."
}

status_all() {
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
  stop) stop_all ;;
  restart) stop_all; start_all ;;
  status) status_all ;;
  *) usage >&2; exit 2 ;;
esac
