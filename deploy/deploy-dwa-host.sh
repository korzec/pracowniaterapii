#!/bin/sh
set -eu

APP_DIR=/projects/dwa-vhosts/pracowniaterapii
DEPLOY_DIR="$APP_DIR/deploy"
site=pracowniaterapii
canonical=
www=
alias=pracowniaterapii.w.korzec-it.pl
canonical=pracowniaterapii.com.pl
www=www.pracowniaterapii.com.pl
cert_name="${canonical:-$alias}"
FINAL_SOURCE="$DEPLOY_DIR/nginx-$site.host.conf"
BOOTSTRAP_SOURCE="$DEPLOY_DIR/nginx-$site.host-bootstrap.conf"
BACKUP="$DEPLOY_DIR/nginx-$site.host.previous.conf"
NGINX_CONFIG="/etc/nginx/conf.d/$site.conf"
CERT_DIR="/etc/letsencrypt/live/$cert_name"
HAD_CONFIG=0

log() { printf '[%s] %s\n' "$site" "$*" >&2; }

[ -s "$FINAL_SOURCE" ] && [ -s "$BOOTSTRAP_SOURCE" ] || { log 'Missing vhost source'; exit 2; }
[ ! -e "$BACKUP" ] && [ ! -L "$BACKUP" ] || { log "Inspect previous rollback backup: $BACKUP"; exit 2; }
[ ! -L "$NGINX_CONFIG" ] || { log 'Refusing a symlinked vhost'; exit 2; }
diagnose_tls_certificate() {
  host=$1
  log "Certificate presented to local HTTPS request for $host:"
  curl --noproxy '*' --insecure --silent --show-error --verbose --max-time 10 \
    --resolve "$host:443:127.0.0.1" --output /dev/null "https://$host/" 2>&1 \
    | grep -Ei 'Connected to|subject:|issuer:|subjectAltName:|certificate verify result' || true
}
# Reject a hostname already owned by another enabled vhost.
for config in /etc/nginx/conf.d/*.conf; do
  [ -f "$config" ] || continue
  [ "$config" = "$NGINX_CONFIG" ] && continue
  for name in "$alias" "$canonical" "$www"; do
    [ -n "$name" ] || continue
    if awk -v host="$name" '$1 == "server_name" { for (i = 2; i <= NF; i++) { sub(/;$/, "", $i); if ($i == host) found = 1 } } END { exit !found }' "$config"; then
      log "Hostname already belongs to $config: $name"
      exit 2
    fi
  done
done
command -v certbot >/dev/null || { log 'Install host Certbot and configure its contact email first'; exit 2; }

if [ -e "$NGINX_CONFIG" ]; then
  [ -f "$NGINX_CONFIG" ] && [ -r "$NGINX_CONFIG" ] || exit 2
  cp "$NGINX_CONFIG" "$BACKUP"
  HAD_CONFIG=1
fi

restore_previous_config() {
  if [ "$HAD_CONFIG" -eq 1 ]; then
    sudo -n /usr/bin/install -m 644 "$BACKUP" "$NGINX_CONFIG" || return 1
  else
    sudo -n /usr/bin/rm -f "$NGINX_CONFIG" || return 1
  fi
  sudo -n /usr/sbin/nginx -t || return 1
  sudo -n /usr/bin/systemctl reload-or-restart nginx || return 1
}
on_exit() {
  status=$?
  trap - EXIT
  if [ "$status" -ne 0 ]; then
    log 'Deployment failed; restoring only this site vhost.'
    if restore_previous_config; then
      rm -f "$BACKUP"
    else
      log "Rollback failed; inspect $BACKUP and $NGINX_CONFIG"
    fi
  else
    rm -f "$BACKUP"
  fi
  exit "$status"
}
trap on_exit EXIT

# Host Certbot validates against this webroot; create it with the narrowly scoped sudo rule.
sudo -n /usr/bin/install -d -m 755 /var/www/html/.well-known/acme-challenge

source="$BOOTSTRAP_SOURCE"
if sudo -n /usr/bin/test -s "$CERT_DIR/fullchain.pem" &&
   sudo -n /usr/bin/test -s "$CERT_DIR/privkey.pem"; then
  source="$FINAL_SOURCE"
fi
sudo -n /usr/bin/install -m 644 "$source" "$NGINX_CONFIG"
sudo -n /usr/sbin/nginx -t
sudo -n /usr/bin/systemctl reload-or-restart nginx

# Preserve the existing certificate lineage and exact set of names.
if [ -n "$canonical" ]; then
  sudo -n /usr/bin/certbot certonly --non-interactive --agree-tos --webroot \
    --webroot-path /var/www/html --cert-name "$cert_name" \
    --domain "$canonical" --domain "$www" --domain "$alias" \
    --keep-until-expiring --deploy-hook '/usr/bin/systemctl reload nginx'
else
  sudo -n /usr/bin/certbot certonly --non-interactive --agree-tos --webroot \
    --webroot-path /var/www/html --cert-name "$cert_name" --domain "$alias" \
    --keep-until-expiring --deploy-hook '/usr/bin/systemctl reload nginx'
fi

sudo -n /usr/bin/install -m 644 "$FINAL_SOURCE" "$NGINX_CONFIG"
sudo -n /usr/sbin/nginx -t
sudo -n /usr/bin/systemctl reload-or-restart nginx

for host in "$alias" "$canonical" "$www"; do
  [ -n "$host" ] || continue
  if ! html="$(curl --noproxy '*' --fail --silent --show-error --max-time 20 \
    --resolve "$host:443:127.0.0.1" "https://$host/")"; then
    log "HTTPS request failed for $host"
    diagnose_tls_certificate "$host"
    exit 1
  fi
  printf '%s' "$html" | grep -qi '<html' || { log "Unexpected upstream response for $host"; exit 1; }
done
log 'HTTPS checks passed for all configured DWA static site hostnames.'
