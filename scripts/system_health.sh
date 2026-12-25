#!/usr/bin/env bash
# Collect host health metrics for monitoring or cron/systemd timers.
set -euo pipefail

readonly LOG_FILE="${LOG_FILE:-health_log.txt}"
readonly MAX_LOG_BYTES="${MAX_LOG_BYTES:-1048576}"
readonly CRITICAL_DISK=95
readonly CRITICAL_CPU=98
readonly CRITICAL_MEM=95

DISK_THRESHOLD=80
CPU_THRESHOLD=90
MEM_THRESHOLD=85
JSON_OUTPUT=false

usage() {
  cat <<'EOF'
Usage: system_health.sh [OPTIONS]

Collect CPU, memory, disk usage, load average, and top memory processes.

Options:
  --disk PERCENT   Disk usage warning threshold (default: 80)
  --cpu PERCENT    CPU usage warning threshold (default: 90)
  --mem PERCENT    Memory usage warning threshold (default: 85)
  --json           Print a single JSON object to stdout
  --help           Show this help message

Exit codes:
  0  healthy
  1  warning (threshold exceeded)
  2  critical
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --disk)
      DISK_THRESHOLD="${2:?--disk requires a value}"
      shift 2
      ;;
    --cpu)
      CPU_THRESHOLD="${2:?--cpu requires a value}"
      shift 2
      ;;
    --mem)
      MEM_THRESHOLD="${2:?--mem requires a value}"
      shift 2
      ;;
    --json)
      JSON_OUTPUT=true
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

rotate_log() {
  if [[ ! -f "${LOG_FILE}" ]]; then
    return 0
  fi

  local size
  size="$(wc -c <"${LOG_FILE}" | tr -d ' ')"
  if ((size > MAX_LOG_BYTES)); then
    mv -f "${LOG_FILE}" "${LOG_FILE}.1"
    : >"${LOG_FILE}"
  fi
}

read_cpu_usage() {
  awk '/^cpu / {
    idle=$5; total=0;
    for (i=2; i<=NF; i++) total+=$i;
    if (total == 0) { print 0; exit }
    printf "%d\n", 100 - (idle * 100 / total)
  }' /proc/stat
}

read_mem_usage() {
  local total available
  total="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)"
  available="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)"
  echo $((100 - (available * 100 / total)))
}

read_disk_lines() {
  df -P -B1 --output=target,pcent | tail -n +2 | while read -r mount use; do
    use="${use%%%}"
    printf '%s %s\n' "${mount}" "${use}"
  done
}

max_disk_usage() {
  local max=0 mount use
  while read -r mount use; do
    if ((use > max)); then
      max=${use}
    fi
  done < <(read_disk_lines)
  echo "${max}"
}

read_load_avg() {
  awk '{print $1, $2, $3}' /proc/loadavg
}

read_top_memory_processes() {
  ps -eo pid,comm,%mem,rss --sort=-rss | awk 'NR<=6 {printf "%s %s mem=%s%% rss=%sKB\n", $1, $2, $3, $4}' | tail -n +2
}

TIMESTAMP="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
CPU_USAGE="$(read_cpu_usage)"
MEM_USAGE="$(read_mem_usage)"
DISK_USAGE="$(max_disk_usage)"
LOAD_AVG="$(read_load_avg)"
TOP_PROCS=()
while IFS= read -r line; do
  TOP_PROCS+=("${line}")
done < <(read_top_memory_processes)

WARNINGS=()
CRITICALS=()
EXIT_CODE=0

if ((DISK_USAGE >= DISK_THRESHOLD)); then
  WARNINGS+=("disk usage ${DISK_USAGE}% >= ${DISK_THRESHOLD}%")
fi
if ((CPU_USAGE >= CPU_THRESHOLD)); then
  WARNINGS+=("cpu usage ${CPU_USAGE}% >= ${CPU_THRESHOLD}%")
fi
if ((MEM_USAGE >= MEM_THRESHOLD)); then
  WARNINGS+=("memory usage ${MEM_USAGE}% >= ${MEM_THRESHOLD}%")
fi

if ((DISK_USAGE >= CRITICAL_DISK)); then
  CRITICALS+=("disk usage ${DISK_USAGE}% >= ${CRITICAL_DISK}%")
fi
if ((CPU_USAGE >= CRITICAL_CPU)); then
  CRITICALS+=("cpu usage ${CPU_USAGE}% >= ${CRITICAL_CPU}%")
fi
if ((MEM_USAGE >= CRITICAL_MEM)); then
  CRITICALS+=("memory usage ${MEM_USAGE}% >= ${CRITICAL_MEM}%")
fi

if ((${#CRITICALS[@]} > 0)); then
  EXIT_CODE=2
elif ((${#WARNINGS[@]} > 0)); then
  EXIT_CODE=1
fi

STATUS="healthy"
if [[ ${EXIT_CODE} -eq 1 ]]; then
  STATUS="warning"
elif [[ ${EXIT_CODE} -eq 2 ]]; then
  STATUS="critical"
fi

TOP_JSON="["
first=true
for line in "${TOP_PROCS[@]}"; do
  [[ "${first}" == true ]] && first=false || TOP_JSON+=","
  TOP_JSON+="\"${line//\"/\\\"}\""
done
TOP_JSON+="]"

TEXT_BLOCK="=== Health check ${TIMESTAMP} ===
cpu_percent=${CPU_USAGE}
memory_percent=${MEM_USAGE}
disk_percent_max=${DISK_USAGE}
load_average=${LOAD_AVG}
top_memory_processes:"

for line in "${TOP_PROCS[@]}"; do
  TEXT_BLOCK+="
  - ${line}"
done

for msg in "${WARNINGS[@]}"; do
  TEXT_BLOCK+="
[WARNING] ${msg}"
done

for msg in "${CRITICALS[@]}"; do
  TEXT_BLOCK+="
[CRITICAL] ${msg}"
done

JSON_LINE="$(printf '{"timestamp":"%s","cpu_percent":%s,"memory_percent":%s,"disk_percent_max":%s,"load_average":"%s","top_memory_processes":%s,"status":"%s"}' \
  "${TIMESTAMP}" "${CPU_USAGE}" "${MEM_USAGE}" "${DISK_USAGE}" "${LOAD_AVG}" "${TOP_JSON}" "${STATUS}")"

{
  echo "${TEXT_BLOCK}"
  echo "${JSON_LINE}"
} >>"${LOG_FILE}"

if [[ "${JSON_OUTPUT}" == true ]]; then
  printf '%s\n' "${JSON_LINE}"
else
  printf '%s\n' "${TEXT_BLOCK}"
fi

rotate_log
exit "${EXIT_CODE}"