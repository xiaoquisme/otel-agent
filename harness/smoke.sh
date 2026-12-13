#!/usr/bin/env bash
# 本机常驻代理 (:45638) 升级后的冒烟验收脚本。
# 典型流程：
#   uv tool install --force .
#   otel-agent proxy restart
#   bash harness/smoke.sh
set -euo pipefail

PORT="${OTEL_AGENT_PORT:-45638}"
HOST="${OTEL_AGENT_HOST:-127.0.0.1}"
HEALTH_URL="http://${HOST}:${PORT}/health"

fail=0
ok()  { echo "PASS  $1"; }
bad() { echo "FAIL  $1"; fail=1; }

if command -v otel-agent >/dev/null 2>&1; then
  ok "otel-agent binary: $(command -v otel-agent)"
else
  bad "otel-agent binary not found in PATH"
  exit 1
fi

if otel-agent proxy status; then
  ok "otel-agent proxy status"
else
  bad "otel-agent proxy status"
fi

if curl --fail --silent --show-error --max-time 5 "$HEALTH_URL" >/dev/null; then
  ok "GET $HEALTH_URL"
else
  bad "GET $HEALTH_URL"
fi

if otel-agent doctor; then
  ok "otel-agent doctor"
else
  bad "otel-agent doctor"
fi

exit "$fail"
