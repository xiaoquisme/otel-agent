#!/usr/bin/env bash
# 构建前端并同步到已跟踪的 src/otel_agent/dashboard/frontend_dist/。
# 避免 AGENTS.md / docs/pitfalls.md 记录的 Dashboard CLI landmine 与 iCloud 冲突残留。
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FRONTEND_DIR="$REPO_ROOT/frontend"
DIST_SRC="$FRONTEND_DIR/dist"
DIST_DEST="$REPO_ROOT/src/otel_agent/dashboard/frontend_dist"

echo "[sync-frontend] Building frontend (tsc -b && vite build)..."
(cd "$FRONTEND_DIR" && npm run build)

if [ ! -f "$DIST_SRC/index.html" ]; then
  echo "[sync-frontend] ERROR: $DIST_SRC/index.html not found after build" >&2
  exit 1
fi

echo "[sync-frontend] Syncing $DIST_SRC -> $DIST_DEST"
rm -rf "$DIST_DEST"
mkdir -p "$DIST_DEST"
cp -R "$DIST_SRC"/. "$DIST_DEST"/

conflicts="$(find "$DIST_DEST" -type f 2>/dev/null | grep -E ' [0-9]+(\.[^/]+)?$' || true)"
if [ -n "$conflicts" ]; then
  echo "[sync-frontend] ERROR: conflict copy files found in $DIST_DEST:" >&2
  echo "$conflicts" >&2
  exit 1
fi

echo "[sync-frontend] Done. Files in frontend_dist:"
find "$DIST_DEST" -type f | sed "s|^$REPO_ROOT/||" | sort
