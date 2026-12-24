#!/bin/bash
set -euo pipefail

exec > >(tee /var/log/user-data.log | logger -t user-data -s 2>/dev/console) 2>&1

APP_PORT="${app_port}"
AWS_REGION="${aws_region}"
APP_ENV="${environment}"
LOG_LEVEL="${app_log_level}"
LOG_GROUP="${log_group_name}"
ECR_REGISTRY="${ecr_registry}"
ECR_REPOSITORY="${ecr_repository}"
APP_IMAGE="${app_image}"
CONTAINER_NAME="${container_name}"
STATE_DIR="${state_dir}"
TAG_FILE="$${STATE_DIR}/current_tag"

dnf update -y
dnf install -y docker curl jq

systemctl enable --now docker

install -d -m 0755 "$${STATE_DIR}"

ecr_login() {
  aws ecr get-login-password --region "$${AWS_REGION}" \
    | docker login --username AWS --password-stdin "$${ECR_REGISTRY}"
}

run_app() {
  local image="$1"
  docker pull "$${image}"
  docker stop "$${CONTAINER_NAME}" 2>/dev/null || true
  docker rm "$${CONTAINER_NAME}" 2>/dev/null || true
  docker run -d \
    --name "$${CONTAINER_NAME}" \
    --restart unless-stopped \
    -p "$${APP_PORT}:$${APP_PORT}" \
    -e NODE_ENV=production \
    -e PORT="$${APP_PORT}" \
    -e LOG_LEVEL="$${LOG_LEVEL}" \
    -e APP_ENV="$${APP_ENV}" \
    -e APP_VERSION="$${image##*:}" \
    --cpus 0.50 \
    --memory 256m \
    --security-opt no-new-privileges:true \
    --log-driver=awslogs \
    --log-opt awslogs-region="$${AWS_REGION}" \
    --log-opt awslogs-group="$${LOG_GROUP}" \
    --log-opt awslogs-stream="ec2/$${CONTAINER_NAME}" \
    --log-opt awslogs-create-group=false \
    "$${image}"
}

if [[ -n "$${APP_IMAGE}" ]]; then
  ecr_login
  run_app "$${APP_IMAGE}"
  echo "$${APP_IMAGE}" > "$${TAG_FILE}"
  for _ in $(seq 1 30); do
    if curl -fsS "http://127.0.0.1:$${APP_PORT}/health" >/dev/null; then
      echo "Application healthy"
      exit 0
    fi
    sleep 2
  done
  echo "Application failed health check during bootstrap" >&2
  exit 1
else
  echo "No initial image configured; host ready for CI deploy via SSM"
fi