#!/bin/bash
set -euo pipefail
repo=$(aws ecr describe-repositories --repository-names opsdesk --query 'repositories[0].repositoryUri' --output text)
export DOCKER_CONFIG=$(mktemp -d)
trap 'rm -rf "$DOCKER_CONFIG"' EXIT
aws ecr get-login-password | docker login --username AWS --password-stdin "${repo%/*}"
docker tag "opsdesk:$RELEASE" "$repo:$RELEASE"
docker push "$repo:$RELEASE"
