#!/usr/bin/env bash
set -uo pipefail
export LC_ALL=C

PASS=0
FAIL=0
check() {
    local desc="$1" expected="$2" actual="$3"
    if [[ "$actual" == "$expected" ]]; then
        printf '  [OK]   %s\n' "$desc"
        ((PASS += 1))
    else
        printf '  [FAIL] %s (expected: %s, actual: %s)\n' "$desc" "$expected" "$actual"
        ((FAIL += 1))
    fi
}

printf 'Configuration audit: %s, %s\n' "$(hostname -f)" "$(date '+%Y-%m-%d %H:%M')"
echo '[1] SSH'
sshd_config=$(sudo sshd -T) || sshd_config=''
sshd_value() { awk -v key="$1" '$1 == key {print $2}' <<< "$sshd_config"; }
check 'Root login disabled' no "$(sshd_value permitrootlogin)"
check 'Password authentication disabled' no "$(sshd_value passwordauthentication)"
port_status=fail
if awk '$1 == "port" {seen=1; if ($2 !~ /^[0-9]+$/ || $2 == 22) bad=1} END {exit !(seen && !bad)}' <<< "$sshd_config"; then
    port_status=ok
fi
check 'SSH uses a port other than 22' ok "$port_status"
check 'Maximum authentication attempts' 3 "$(sshd_value maxauthtries)"

echo '[2] Firewall'
ufw_status=$(sudo ufw status verbose) || ufw_status=''
check 'Firewall enabled' active "$(awk '/^Status:/ {print $2}' <<< "$ufw_status")"
check 'Incoming default policy' 'deny (incoming)' "$(awk -F'[:,]' '/^Default:/ {sub(/^[[:space:]]+/, "", $2); print $2}' <<< "$ufw_status")"

echo '[3] User accounts'
awk -F: '$3 >= 1000 && $3 < 65534 {printf "    %s (uid=%s)\n", $1, $3}' /etc/passwd

echo '[4] Web server'
check 'Nginx active' active "$(systemctl is-active nginx)"
nginx_config=fail
if sudo nginx -t; then nginx_config=ok; fi
check 'Nginx configuration syntax' ok "$nginx_config"
cert_days=${AUDIT_CERT_MIN_DAYS:-30}
cert_status=fail
if [[ "$cert_days" =~ ^[1-9][0-9]{0,4}$ ]] && \
        openssl x509 -in /etc/ssl/certs/devops.crt -noout -checkend "$((cert_days * 86400))" >/dev/null; then
    cert_status=ok
fi
check "Certificate valid for at least $cert_days days" ok "$cert_status"
writable_paths=$(find /var/www/devops-site -perm -o+w) || writable_paths='find failed'
check 'No world-writable paths in web root' '' "$writable_paths"
check 'TLS private key permissions' 600 "$(sudo stat -c '%a' /etc/ssl/private/devops.key)"

echo '[5] Containers'
check 'Docker active' active "$(systemctl is-active docker)"
check 'Database healthy' healthy "$(docker inspect -f '{{.State.Health.Status}}' app-db-1)"
listeners=$(ss -H -tln) || listeners=''
port_status=fail
if awk '$4 == "127.0.0.1:5000" {app=1; next} $4 ~ /:(5000|5432)$/ {bad=1} END {exit !(app && !bad)}' <<< "$listeners"; then
    port_status=ok
fi
check 'App on loopback only; no published PostgreSQL port' ok "$port_status"
check 'Compose dotenv permissions' 600 "$(stat -c '%a' "$HOME/app/.env")"

printf 'Passed: %d, failed: %d\n' "$PASS" "$FAIL"
if ((FAIL > 0)); then exit 1; fi
