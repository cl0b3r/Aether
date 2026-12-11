#!/usr/bin/env bash
set -euo pipefail

MOD_NAME="openvpn"
CFG_DIR="/opt/aether/modules/config/openvpn"
LOG_DIR="/opt/aether/modules/logs/openvpn"
AUTO_DIR="/opt/aether/modules/automation/openvpn"
PKI_DIR="/etc/openvpn/easy-rsa"
SERVER_CONF="/etc/openvpn/server/server.conf"
VPN_SERVER_IP="${VPN_SERVER_IP:-127.0.0.1}"

prepare_dirs() {
  mkdir -p "$CFG_DIR" "$LOG_DIR" "$AUTO_DIR" /etc/openvpn/server /var/log/openvpn
}

cmd_install() {
  prepare_dirs
  if ! dpkg -s openvpn easy-rsa >/dev/null 2>&1; then
    DEBIAN_FRONTEND=noninteractive apt-get update -y
    DEBIAN_FRONTEND=noninteractive apt-get install -y openvpn easy-rsa
  fi

  if [ ! -d "$PKI_DIR" ]; then
    make-cadir "$PKI_DIR"
  fi

  cd "$PKI_DIR"
  if [ ! -d "${PKI_DIR}/pki" ]; then
    ./easyrsa init-pki
    EASYRSA_BATCH=1 ./easyrsa build-ca nopass
    EASYRSA_BATCH=1 ./easyrsa build-server-full server nopass
    ./easyrsa gen-dh
    openvpn --genkey secret "${PKI_DIR}/pki/ta.key"
  fi

  cp -f "${PKI_DIR}/pki/ca.crt" "${PKI_DIR}/pki/issued/server.crt" \
       "${PKI_DIR}/pki/private/server.key" "${PKI_DIR}/pki/dh.pem" \
       "${PKI_DIR}/pki/ta.key" /etc/openvpn/server/

  cat > "$SERVER_CONF" <<EOF
port 1194
proto udp
dev tun
ca /etc/openvpn/server/ca.crt
cert /etc/openvpn/server/server.crt
key /etc/openvpn/server/server.key
dh /etc/openvpn/server/dh.pem
tls-auth /etc/openvpn/server/ta.key 0
topology subnet
server 10.8.0.0 255.255.255.0
ifconfig-pool-persist /var/log/openvpn/ipp.txt
keepalive 10 120
cipher AES-256-GCM
persist-key
persist-tun
status /var/log/openvpn/openvpn-status.log
log-append /var/log/openvpn/openvpn.log
verb 3
EOF

  cp -f "$SERVER_CONF" "${CFG_DIR}/server.conf"
  sysctl -w net.ipv4.ip_forward=1 >/dev/null
  echo "[OK] Modulo $MOD_NAME y PKI easy-rsa listos."
}

cmd_start() {
  sysctl -w net.ipv4.ip_forward=1 >/dev/null
  systemctl start openvpn-server@server
  echo "[OK] OpenVPN iniciado."
}

cmd_stop() {
  systemctl stop openvpn-server@server
  echo "[OK] OpenVPN detenido."
}

cmd_status() {
  if systemctl is-active --quiet openvpn-server@server; then
    echo "ACTIVO: openvpn-server@server esta en ejecucion."
    cat /var/log/openvpn/openvpn-status.log 2>/dev/null || true
    exit 0
  else
    echo "INACTIVO: openvpn-server@server esta detenido."
    exit 1
  fi
}

cmd_config() {
  prepare_dirs
  [ -f "${CFG_DIR}/server.conf" ] || { echo "Falta ${CFG_DIR}/server.conf" >&2; exit 1; }
  cp -f "${CFG_DIR}/server.conf" "$SERVER_CONF"
  systemctl restart openvpn-server@server
  echo "[OK] Configuracion de OpenVPN aplicada."
}

cmd_logs() {
  prepare_dirs
  local out_file="${LOG_DIR}/alerts.log"
  {
    echo "=== Ultimas lineas openvpn.log ==="
    tail -n 25 /var/log/openvpn/openvpn.log 2>/dev/null || true
    echo "=== Avisos/errores TLS o conexion ==="
    grep -iE "error|tls error|auth failed|fatal" /var/log/openvpn/openvpn.log 2>/dev/null | tail -n 20 || true
  } | tee "$out_file"
}

cmd_action() {
  prepare_dirs
  local client_name="cliente_aether_$(date +%H%M%S)"
  local ovpn_file="${AUTO_DIR}/${client_name}.ovpn"
  cd "$PKI_DIR"
  EASYRSA_BATCH=1 ./easyrsa build-client-full "$client_name" nopass

  cat > "$ovpn_file" <<EOF
client
dev tun
proto udp
remote ${VPN_SERVER_IP} 1194
resolv-retry infinite
nobind
persist-key
persist-tun
remote-cert-tls server
cipher AES-256-GCM
verb 3
<ca>
$(cat "${PKI_DIR}/pki/ca.crt")
</ca>
<cert>
$(sed -n '/BEGIN CERTIFICATE/,/END CERTIFICATE/p' "${PKI_DIR}/pki/issued/${client_name}.crt")
</cert>
<key>
$(cat "${PKI_DIR}/pki/private/${client_name}.key")
</key>
<tls-auth>
$(cat "${PKI_DIR}/pki/ta.key")
</tls-auth>
key-direction 1
EOF
  echo "[OK] Perfil cliente generado en $ovpn_file."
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