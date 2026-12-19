#!/bin/bash
set -euo pipefail
export AWS_DEFAULT_REGION=us-west-2 AWS_PAGER=""
image=$1
ca=/etc/pki/tls/certs/rds-global-bundle.pem
test -s "$ca"
exec 9>/run/opsdesk-deploy.lock
flock -n 9
export DOCKER_CONFIG=$(mktemp -d)
trap 'rm -rf "$DOCKER_CONFIG"' EXIT
aws ecr get-login-password | docker login --username AWS --password-stdin "${image%%/*}"
docker pull "$image"
secret=$(aws secretsmanager get-secret-value --secret-id opsdesk/app/database --query SecretString --output text)
field() { jq -er --arg key "$1" '.[$key] | strings | select(length > 0)' <<<"$secret"; }
DB_USER=$(field username)
DB_PASSWORD=$(field password)
DB_HOST=$(field host)
DB_NAME=$(field dbname)
[[ "$DB_USER" == opsdesk_app && "$DB_NAME" == opsdesk && "$DB_HOST" == *.us-west-2.rds.amazonaws.com ]]
unset secret
export DB_USER DB_PASSWORD DB_HOST DB_NAME
start_app() {
  docker run -d --name "$1" --restart "$2" -p "$3" \
    -e DB_USER -e DB_PASSWORD -e DB_HOST -e DB_NAME \
    --mount "type=bind,src=$ca,dst=/etc/ssl/certs/rds-global-bundle.pem,readonly" "$image"
}
verify() {
  for i in {1..15}; do
    if curl -fs --max-time 5 "http://127.0.0.1:$1/health" | jq -e '.status=="healthy"' >/dev/null &&
       curl -fs --max-time 6 "http://127.0.0.1:$1/" | grep -q 'Incident Dashboard'; then
      return 0
    fi
    sleep 2
  done
  return 1
}
docker inspect opsdesk-app >/dev/null
start_app opsdesk-candidate no 127.0.0.1:15001:5000
if ! verify 15001; then
  docker rm -f opsdesk-candidate
  exit 1
fi
docker rm -f opsdesk-candidate
if docker inspect opsdesk-previous >/dev/null 2>&1; then docker rm opsdesk-previous; fi
docker rename opsdesk-app opsdesk-previous
if ! docker stop opsdesk-previous; then docker rename opsdesk-previous opsdesk-app; exit 1; fi
if start_app opsdesk-app unless-stopped 5000:5000 && verify 5000; then
  echo 'Dashboard and health check passed'
else
  docker rm -f opsdesk-app || true
  docker rename opsdesk-previous opsdesk-app
  docker start opsdesk-app
  verify 5000
  echo 'Restored previous container'
  exit 1
fi
