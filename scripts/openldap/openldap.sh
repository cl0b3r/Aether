#!/usr/bin/env bash
set -euo pipefail

MOD_NAME="openldap"
CFG_DIR="/opt/aether/modules/config/openldap"
LOG_DIR="/opt/aether/modules/logs/openldap"
AUTO_DIR="/opt/aether/modules/automation/openldap"
LDAP_DOMAIN="${LDAP_DOMAIN:-aether.local}"
LDAP_ORG="${LDAP_ORG:-AetherCorp}"
LDAP_ADMIN_PASS="${LDAP_ADMIN_PASS:-Admin1234!}"
BASE_DN="dc=${LDAP_DOMAIN//./,dc=}"
LDIF_FILE="${CFG_DIR}/base.ldif"

prepare_dirs() {
  mkdir -p "$CFG_DIR" "$LOG_DIR" "$AUTO_DIR"
}

write_base_ldif() {
  cat > "$LDIF_FILE" <<EOF
dn: ou=Usuarios,${BASE_DN}
objectClass: organizationalUnit
ou: Usuarios

dn: ou=Grupos,${BASE_DN}
objectClass: organizationalUnit
ou: Grupos
EOF
}

cmd_install() {
  prepare_dirs
  write_base_ldif
  if ! dpkg -s slapd >/dev/null 2>&1; then
    debconf-set-selections <<EOF
slapd slapd/internal/generated_adminpw password ${LDAP_ADMIN_PASS}
slapd slapd/internal/adminpw password ${LDAP_ADMIN_PASS}
slapd slapd/password1 password ${LDAP_ADMIN_PASS}
slapd slapd/password2 password ${LDAP_ADMIN_PASS}
slapd slapd/domain string ${LDAP_DOMAIN}
slapd shared/organization string ${LDAP_ORG}
slapd slapd/backend string MDB
slapd slapd/purge_database boolean false
slapd slapd/move_old_database boolean true
EOF
    DEBIAN_FRONTEND=noninteractive apt-get update -y
    DEBIAN_FRONTEND=noninteractive apt-get install -y slapd ldap-utils
  fi
  echo "[OK] Modulo $MOD_NAME instalado ($BASE_DN)."
}

cmd_start() {
  systemctl start slapd
  echo "[OK] OpenLDAP iniciado."
}

cmd_stop() {
  systemctl stop slapd
  echo "[OK] OpenLDAP detenido."
}

cmd_status() {
  if systemctl is-active --quiet slapd; then
    echo "ACTIVO: slapd esta en ejecucion."
    ldapsearch -x -H ldap://localhost -b "$BASE_DN" "(objectClass=*)" dn 2>/dev/null || true
    exit 0
  else
    echo "INACTIVO: slapd esta detenido."
    exit 1
  fi
}

cmd_config() {
  prepare_dirs
  write_base_ldif
  ldapadd -x -H ldap://localhost -D "cn=admin,${BASE_DN}" -w "$LDAP_ADMIN_PASS" -f "$LDIF_FILE" 2>/dev/null || true
  echo "[OK] Estructura base LDIF aplicada/verificada en $BASE_DN."
}

cmd_logs() {
  prepare_dirs
  local out_file="${LOG_DIR}/alerts.log"
  {
    echo "=== Ultimos registros slapd ==="
    journalctl -u slapd -n 25 --no-pager 2>/dev/null || grep -i "slapd" /var/log/syslog 2>/dev/null | tail -n 25 || true
    echo "=== Avisos/errores slapd ==="
    (journalctl -u slapd --no-pager 2>/dev/null || grep -i "slapd" /var/log/syslog 2>/dev/null || true) | grep -iE "err|fail|invalid|denied" | tail -n 20 || true
  } | tee "$out_file"
}

cmd_action() {
  prepare_dirs
  local ts backup_file
  ts="$(date +%Y%m%d_%H%M%S)"
  backup_file="${AUTO_DIR}/ldap_${ts}.ldif"
  slapcat -b "$BASE_DN" -l "$backup_file"
  echo "[OK] Backup LDIF creado en $backup_file."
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