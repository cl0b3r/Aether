#!/bin/bash
# Instala Aether. Uso: sudo ./install.sh

set -e

if [[ "$UID" != "0" ]]; then
    echo "Este script debe ser ejecutado como root usa sudo ./install.sh"
    exit 1
fi

# Usuario del demonio
if [[ "$(cat /etc/passwd | grep -E "^aether:")" == "" ]] ;then
    useradd --system --shell /usr/sbin/nologin aether
fi



# Código
mkdir -p /opt/aether
cp -r bin core cli agent modules scripts /opt/aether/
chmod +x /opt/aether/bin/aether
ln -sf /opt/aether/bin/aether /usr/local/bin/aether

# Configuración (cp -n: no pisa la que ya exista)
mkdir -p /etc/aether
cp etc/aether.conf /etc/aether/
cp etc/modules.json /etc/aether/

chown -R aether:aether /etc/aether
chmod 600 /etc/aether/modules.json

# Logs
mkdir -p /var/log/aether
chown aether:aether /var/log/aether

echo "Aether instalado"