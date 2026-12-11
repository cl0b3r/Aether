#!/usr/bin/env bash
set -euo pipefail

MOD_NAME="apache"
CFG_DIR="/opt/aether/modules/config/apache"
LOG_DIR="/opt/aether/modules/logs/apache"
AUTO_DIR="/opt/aether/modules/automation/apache"
SITE_CONF="/etc/apache2/sites-available/000-default.conf"
MANAGED_CONF="${CFG_DIR}/000-default.conf"

prepare_dirs() {
  mkdir -p "$CFG_DIR" "$LOG_DIR" "$AUTO_DIR"
}

cmd_install() {
  prepare_dirs
  if ! dpkg -s apache2 >/dev/null 2>&1; then
    DEBIAN_FRONTEND=noninteractive apt-get update -y
    DEBIAN_FRONTEND=noninteractive apt-get install -y apache2
  fi
  if [ ! -f "$MANAGED_CONF" ] && [ -f "$SITE_CONF" ]; then
    cp "$SITE_CONF" "$MANAGED_CONF"
  fi
  echo "[OK] Modulo $MOD_NAME instalado."
}

cmd_start() {
  prepare_dirs
  systemctl start apache2
  echo "[OK] Apache iniciado."
}

cmd_stop() {
  systemctl stop apache2
  echo "[OK] Apache detenido."
}

cmd_status() {
  if systemctl is-active --quiet apache2; then
    echo "ACTIVO: apache2 esta en ejecucion."
    exit 0
  else
    echo "INACTIVO: apache2 esta detenido."
    exit 1
  fi
}

cmd_config() {
  prepare_dirs
  [ -f "$MANAGED_CONF" ] || { echo "Falta $MANAGED_CONF" >&2; exit 1; }
  cp "$MANAGED_CONF" "$SITE_CONF"
  apache2ctl configtest
  systemctl reload apache2
  echo "[OK] Configuracion de Apache aplicada y recargada."
}

cmd_logs() {
  prepare_dirs
  local out_file="${LOG_DIR}/alerts.log"
  {
    echo "=== Ultimas lineas error.log ==="
    tail -n 20 /var/log/apache2/error.log 2>/dev/null || true
    echo "=== Avisos/errores detectados ==="
    grep -iE "error|crit|emerg| 500 " /var/log/apache2/error.log /var/log/apache2/access.log 2>/dev/null | tail -n 20 || true
  } | tee "$out_file"
}

cmd_action() {
  prepare_dirs
  local ts backup_path
  ts="$(date +%Y%m%d_%H%M%S)"
  backup_path="${AUTO_DIR}/apache_conf_${ts}.tar.gz"
  tar -czf "$backup_path" /etc/apache2/
  apache2ctl configtest
  systemctl reload apache2
  echo "[OK] Backup guardado en $backup_path y servicio recargado."
}

case "${1:-}" in
  install) cmd_install ;;
  start)   cmd_start ;;
  stop)    cmd_stop ;;
  status)  cmd_status ;;
  config)  cmd_config ;;
  logs)    cmd_logs ;;
  action)  cmd_action ;;
  *)
    echo "Uso: $0 {install|start|stop|status|config|logs|action}" >&2
    exit 1
    ;;
esac