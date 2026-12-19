#!/bin/bash
set -euo pipefail
: "${RELEASE:?Set RELEASE to the Jenkins image tag}"
[[ "$RELEASE" =~ ^[a-f0-9]{12}-[0-9]+$ ]]
export AWS_DEFAULT_REGION=us-west-2
repo=$(aws ecr describe-repositories --repository-names opsdesk --query 'repositories[0].repositoryUri' --output text)
kubectl create namespace opsdesk --dry-run=client -o yaml | kubectl apply -f -
k() { kubectl -n opsdesk "$@"; }
export DOCKER_CONFIG=$(mktemp -d)
trap 'rm -rf "$DOCKER_CONFIG"' EXIT
aws ecr get-login-password | docker login --username AWS --password-stdin "${repo%/*}"
k create secret generic ecr-login --type=kubernetes.io/dockerconfigjson --from-file=".dockerconfigjson=$DOCKER_CONFIG/config.json" --dry-run=client -o yaml | k apply --server-side -f -
curl -fsSL https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem -o "$DOCKER_CONFIG/rds-global-bundle.pem"
k create configmap rds-ca --from-file="$DOCKER_CONFIG/rds-global-bundle.pem" --dry-run=client -o yaml | k apply -f -
aws secretsmanager get-secret-value --secret-id opsdesk/app/database --query SecretString --output text |
 jq -e 'select(.username=="opsdesk_app" and .dbname=="opsdesk") | {apiVersion:"v1",kind:"Secret",metadata:{name:"opsdesk-db",namespace:"opsdesk"},data:({DB_USER:.username,DB_PASSWORD:.password,DB_NAME:.dbname,DB_HOST:.host}|map_values(@base64))}' |
 k apply --server-side -f -
sed "s|IMAGE_PLACEHOLDER|$repo:$RELEASE|" ops/kube.yaml | k apply -f -
k rollout status deployment/opsdesk --timeout=180s
k get pods,svc
