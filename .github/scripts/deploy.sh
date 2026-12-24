#!/usr/bin/env bash
# Deploy the application container on EC2 via AWS SSM Run Command.
set -euo pipefail

readonly CONTAINER_NAME="${CONTAINER_NAME:-devops-app}"
readonly STATE_DIR="${STATE_DIR:-/var/lib/devops-app}"
readonly TAG_FILE="${STATE_DIR}/current_tag"
readonly APP_PORT="${APP_PORT:-8080}"
readonly SMOKE_RETRIES="${SMOKE_RETRIES:-30}"
readonly SMOKE_INTERVAL_SEC="${SMOKE_INTERVAL_SEC:-2}"

usage() {
  cat <<'EOF'
Usage: deploy.sh --image <registry/repo:tag>

Deploys a container image on an EC2 instance using SSM.

Required environment variables:
  AWS_REGION          AWS region (e.g. us-east-1)
  EC2_INSTANCE_ID     Target EC2 instance ID

Optional environment variables:
  CONTAINER_NAME      Docker container name (default: devops-app)
  APP_PORT            Host/container port (default: 8080)
  LOG_LEVEL           Application log level (default: info)
  APP_ENV             Application environment name (default: production)

Options:
  --image IMAGE       Full ECR image reference including tag
  -h, --help          Show this help message
EOF
}

log() {
  printf '[%s] %s\n' "$(date -u +"%Y-%m-%dT%H:%M:%SZ")" "$*"
}

IMAGE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --image)
      IMAGE="${2:-}"
      shift 2
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "${IMAGE}" ]]; then
  echo "Missing required --image argument" >&2
  usage >&2
  exit 2
fi

if [[ -z "${AWS_REGION:-}" ]]; then
  echo "AWS_REGION is required" >&2
  exit 2
fi

if [[ -z "${EC2_INSTANCE_ID:-}" ]]; then
  echo "EC2_INSTANCE_ID is required" >&2
  exit 2
fi

LOG_LEVEL="${LOG_LEVEL:-info}"
APP_ENV="${APP_ENV:-production}"
CLOUDWATCH_LOG_GROUP="${CLOUDWATCH_LOG_GROUP:-}"

# shellcheck disable=SC2016
REMOTE_SCRIPT=$(cat <<EOS
set -euo pipefail
CONTAINER_NAME='${CONTAINER_NAME}'
STATE_DIR='${STATE_DIR}'
TAG_FILE='${TAG_FILE}'
APP_PORT='${APP_PORT}'
NEW_IMAGE='${IMAGE}'
LOG_LEVEL='${LOG_LEVEL}'
APP_ENV='${APP_ENV}'
SMOKE_RETRIES='${SMOKE_RETRIES}'
SMOKE_INTERVAL_SEC='${SMOKE_INTERVAL_SEC}'
AWS_REGION='${AWS_REGION}'
CLOUDWATCH_LOG_GROUP='${CLOUDWATCH_LOG_GROUP}'

run_container() {
  local image="\$1"
  local -a log_opts=()
  docker stop "\${CONTAINER_NAME}" 2>/dev/null || true
  docker rm "\${CONTAINER_NAME}" 2>/dev/null || true
  docker pull "\${image}"
  if [[ -n "\${CLOUDWATCH_LOG_GROUP}" ]]; then
    log_opts=(
      --log-driver=awslogs
      --log-opt "awslogs-region=\${AWS_REGION}"
      --log-opt "awslogs-group=\${CLOUDWATCH_LOG_GROUP}"
      --log-opt "awslogs-stream=ec2/\${CONTAINER_NAME}"
      --log-opt awslogs-create-group=false
    )
  fi
  docker run -d \\
    --name "\${CONTAINER_NAME}" \\
    --restart unless-stopped \\
    -p "\${APP_PORT}:\${APP_PORT}" \\
    -e NODE_ENV=production \\
    -e PORT="\${APP_PORT}" \\
    -e LOG_LEVEL="\${LOG_LEVEL}" \\
    -e APP_ENV="\${APP_ENV}" \\
    -e APP_VERSION="\${image##*:}" \\
    --cpus 0.50 \\
    --memory 256m \\
    --security-opt no-new-privileges:true \\
    "\${log_opts[@]}" \\
  "\${image}"
}

ecr_login() {
  registry="\${NEW_IMAGE%%/*}"
  aws ecr get-login-password --region "\${AWS_REGION}" | docker login --username AWS --password-stdin "\${registry}"
}

wait_for_health() {
  local attempt
  for attempt in \$(seq 1 "\${SMOKE_RETRIES}"); do
    if curl -fsS "http://127.0.0.1:\${APP_PORT}/health" >/dev/null; then
      return 0
    fi
    sleep "\${SMOKE_INTERVAL_SEC}"
  done
  return 1
}

sudo mkdir -p "\${STATE_DIR}"
PREVIOUS_TAG=""
if [[ -f "\${TAG_FILE}" ]]; then
  PREVIOUS_TAG="\$(cat "\${TAG_FILE}")"
fi

ecr_login
if ! run_container "\${NEW_IMAGE}"; then
  echo "Failed to start container with image \${NEW_IMAGE}" >&2
  exit 1
fi

if wait_for_health; then
  echo "\${NEW_IMAGE}" | sudo tee "\${TAG_FILE}" >/dev/null
  echo "Deploy succeeded: \${NEW_IMAGE}"
  exit 0
fi

echo "Smoke test failed for \${NEW_IMAGE}" >&2
if [[ -n "\${PREVIOUS_TAG}" ]]; then
  echo "Rolling back to \${PREVIOUS_TAG}" >&2
  ecr_login
  if run_container "\${PREVIOUS_TAG}" && wait_for_health; then
    echo "\${PREVIOUS_TAG}" | sudo tee "\${TAG_FILE}" >/dev/null
    echo "Rollback succeeded" >&2
    exit 1
  fi
  echo "Rollback failed" >&2
fi
docker stop "\${CONTAINER_NAME}" 2>/dev/null || true
docker rm "\${CONTAINER_NAME}" 2>/dev/null || true
exit 1
EOS
)

log "Sending SSM deploy command to instance ${EC2_INSTANCE_ID}"

COMMAND_ID="$(
  aws ssm send-command \
    --region "${AWS_REGION}" \
    --instance-ids "${EC2_INSTANCE_ID}" \
    --document-name "AWS-RunShellScript" \
    --comment "Deploy ${IMAGE}" \
    --parameters "$(jq -n --arg script "${REMOTE_SCRIPT}" '{commands: [$script]}')" \
    --query "Command.CommandId" \
    --output text
)"

log "SSM command id: ${COMMAND_ID}"

STATUS="InProgress"
ATTEMPTS=0
MAX_ATTEMPTS=90

while [[ "${STATUS}" == "InProgress" || "${STATUS}" == "Pending" ]]; do
  if [[ "${ATTEMPTS}" -ge "${MAX_ATTEMPTS}" ]]; then
    echo "Timed out waiting for SSM command ${COMMAND_ID}" >&2
    exit 1
  fi
  sleep 5
  ATTEMPTS=$((ATTEMPTS + 1))
  INVOCATION="$(aws ssm get-command-invocation \
    --region "${AWS_REGION}" \
    --command-id "${COMMAND_ID}" \
    --instance-id "${EC2_INSTANCE_ID}" \
    --output json)"
  STATUS="$(echo "${INVOCATION}" | jq -r '.Status')"
done

echo "${INVOCATION}" | jq -r '.StandardOutputContent'
if [[ -n "$(echo "${INVOCATION}" | jq -r '.StandardErrorContent')" ]]; then
  echo "${INVOCATION}" | jq -r '.StandardErrorContent' >&2
fi

RESPONSE_CODE="$(echo "${INVOCATION}" | jq -r '.ResponseCode')"
if [[ "${STATUS}" != "Success" || "${RESPONSE_CODE}" != "0" ]]; then
  echo "SSM deploy failed (status=${STATUS}, code=${RESPONSE_CODE})" >&2
  exit 1
fi

log "Deploy completed successfully"