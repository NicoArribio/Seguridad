#!/bin/bash
set -e

echo "======================================"
echo " HARDENING BASE - DEBIAN"
echo "======================================"

echo "[+] Actualizando repositorios..."
apt update -y

echo
echo "[+] Instalando y configurando agente Wazuh..."

apt install -y curl gnupg lsb-release

curl -s https://packages.wazuh.com/key/GPG-KEY-WAZUH | gpg --dearmor > /usr/share/keyrings/wazuh.gpg
echo "deb [signed-by=/usr/share/keyrings/wazuh.gpg] https://packages.wazuh.com/4.x/apt/ stable main" > /etc/apt/sources.list.d/wazuh.list

apt update -y
apt install -y wazuh-agent

sed -i 's|<address>.*</address>|<address>192.168.56.109</address>|' /var/ossec/etc/ossec.conf

systemctl daemon-reexec
systemctl enable wazuh-agent
systemctl start wazuh-agent

echo "[+] Estado Wazuh:"
systemctl is-active wazuh-agent || true

echo
echo "[+] Instalando Lynis para medicion inicial..."
apt install -y lynis

echo
echo "===== SCORE INICIAL LYNIS ====="
lynis audit system | grep "Hardening index" || true

echo
echo "IMPORTANTE:"
echo "Antes de continuar, asegurate de tener acceso SSH por clave funcionando."
echo "Si algo falla, podes recuperar acceso desde la consola de la VM."
echo
read -p "Presiona ENTER para aplicar el hardening..."

echo
echo "[+] Aplicando hardening SSH..."
SSHD_CONFIG="/etc/ssh/sshd_config"

sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin no/' "$SSHD_CONFIG"
sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication no/' "$SSHD_CONFIG"

grep -q "^MaxAuthTries" "$SSHD_CONFIG" || echo "MaxAuthTries 3" >> "$SSHD_CONFIG"
grep -q "^LoginGraceTime" "$SSHD_CONFIG" || echo "LoginGraceTime 30" >> "$SSHD_CONFIG"
grep -q "^X11Forwarding" "$SSHD_CONFIG" || echo "X11Forwarding no" >> "$SSHD_CONFIG"
grep -q "^AllowTcpForwarding" "$SSHD_CONFIG" || echo "AllowTcpForwarding no" >> "$SSHD_CONFIG"

echo "Acceso restringido. Uso autorizado unicamente." > /etc/issue.net
grep -q "^Banner /etc/issue.net" "$SSHD_CONFIG" || echo "Banner /etc/issue.net" >> "$SSHD_CONFIG"

systemctl restart ssh

echo
echo "[+] Configurando firewall UFW..."
apt install -y ufw

ufw default deny incoming
ufw default allow outgoing
ufw allow ssh
ufw --force enable

echo
echo "[+] Configurando auditd..."
apt install -y auditd audispd-plugins

systemctl enable auditd
systemctl start auditd

echo
echo "[+] Configurando actualizaciones automaticas..."
apt install -y unattended-upgrades
dpkg-reconfigure -f noninteractive unattended-upgrades || true

echo
echo "[+] Instalando herramientas adicionales..."
apt install -y fail2ban needrestart apt-listbugs

systemctl enable fail2ban
systemctl start fail2ban

echo
echo "===== VALIDACIONES ====="

echo
echo "[+] Firewall:"
ufw status verbose

echo
echo "[+] Estado de servicios:"
echo -n "SSH: "
systemctl is-active ssh || true

echo -n "Wazuh agent: "
systemctl is-active wazuh-agent || true

echo -n "auditd: "
systemctl is-active auditd || true

echo -n "unattended-upgrades: "
systemctl is-active unattended-upgrades || true

echo -n "fail2ban: "
systemctl is-active fail2ban || true

echo
echo "[+] Permisos de archivos criticos:"
ls -l /etc/passwd /etc/shadow

echo
echo "[+] Puertos abiertos:"
ss -tulnp

echo
echo "===== RESUMEN DE HARDENING ====="

check() {
    if eval "$1"; then
        echo "✔ $2"
    else
        echo "✖ $2"
    fi
}

check "grep -q 'PermitRootLogin no' /etc/ssh/sshd_config" "SSH sin root"
check "grep -q 'PasswordAuthentication no' /etc/ssh/sshd_config" "SSH sin password"
check "grep -q 'MaxAuthTries 3' /etc/ssh/sshd_config" "SSH con limite de intentos"
check "grep -q 'LoginGraceTime 30' /etc/ssh/sshd_config" "SSH con tiempo de login reducido"
check "grep -q 'X11Forwarding no' /etc/ssh/sshd_config" "X11Forwarding deshabilitado"
check "grep -q 'AllowTcpForwarding no' /etc/ssh/sshd_config" "TcpForwarding deshabilitado"
check "grep -q 'Banner /etc/issue.net' /etc/ssh/sshd_config" "Banner configurado"

check "ufw status | grep -q 'Status: active'" "Firewall activo"
check "ufw status verbose | grep -q 'Default: deny (incoming)'" "Firewall deny incoming"

check "systemctl is-active --quiet wazuh-agent" "Wazuh agent activo"
check "systemctl is-active --quiet auditd" "auditd activo"
check "systemctl is-active --quiet unattended-upgrades" "actualizaciones automaticas activas"
check "systemctl is-active --quiet fail2ban" "fail2ban activo"

check "dpkg -s needrestart >/dev/null 2>&1" "needrestart instalado"
check "dpkg -s apt-listbugs >/dev/null 2>&1" "apt-listbugs instalado"

check "ss -tulnp | grep -q 'LISTEN.*:22'" "SSH escuchando"
check "! ss -tulnp | grep -E 'LISTEN.*:(80|443|21|3306|5432|8080)'" "Sin servicios de aplicacion innecesarios"

echo
echo "===== SCORE FINAL LYNIS ====="
lynis audit system | grep "Hardening index" || true

echo
echo "======================================"
echo " HARDENING FINALIZADO"
echo "======================================"
