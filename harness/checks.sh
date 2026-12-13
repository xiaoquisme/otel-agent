#!/usr/bin/env bash
# 计算型验收入口（工具子系统）：确定性检查交给代码，不交给 LLM。
# 本地与 CI 共享同一份脚本。全部通过退出码 0。
#
# 用法：
#   bash harness/checks.sh                    # 默认 L2：全量 pytest + 变更感知前端检查 + 一致性/卫生检查
#   bash harness/checks.sh --fast             # L1 快速内循环：按变更文件筛选 pytest + 变更感知前端检查
#   bash harness/checks.sh --all              # L2 全量：强制跑前后端全部检查
#   bash harness/checks.sh --release          # L3 发布前：--all + 前端 build + uv build wheel & CLI 入口校验
#   bash harness/checks.sh --integration      # 追加 integration 测试（需外网/真实凭证）
#   bash harness/checks.sh --base <git-ref>   # 指定变更对比基准（如 origin/main）
set -u

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

MODE="default"
RUN_INTEGRATION=0
BASE_REF=""

usage() {
  cat <<'EOF'
Usage: bash harness/checks.sh [options]

Options:
  --fast           L1 fast inner loop (changed-file pytest selection + frontend checks if touched)
  --all            L2 full checks (always run both Python and frontend checks)
  --release        L3 release gate (--all + frontend build + wheel build & CLI entry verification)
  --integration    Also run pytest -m "integration" (requires network/credentials)
  --base REF       Git base ref for branch diff detection (default: auto origin/main or main)
  -h, --help       Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --fast) MODE="fast"; shift ;;
    --all) MODE="all"; shift ;;
    --release) MODE="release"; shift ;;
    --integration) RUN_INTEGRATION=1; shift ;;
    --base)
      if [ $# -lt 2 ] || [ -z "${2:-}" ]; then
        echo "ERROR: --base requires a git ref" >&2
        exit 2
      fi
      BASE_REF="$2"
      shift 2
      ;;
    -h|--help) usage; exit 0 ;;
    *)
      echo "ERROR: unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

fail=0
ok()   { echo "PASS  $1"; }
bad()  { echo "FAIL  $1"; fail=1; }
skip() { echo "SKIP  $1"; }

# ── 0. 收集变更文件（合并分支提交 + 工作区/暂存区 + 未跟踪文件） ──
if [ -z "$BASE_REF" ]; then
  if git rev-parse --verify --quiet origin/main >/dev/null 2>&1; then
    BASE_REF="origin/main"
  elif git rev-parse --verify --quiet main >/dev/null 2>&1; then
    BASE_REF="main"
  fi
fi

collect_changed_files() {
  {
    if [ -n "$BASE_REF" ] && git rev-parse --verify --quiet "$BASE_REF" >/dev/null 2>&1; then
      git diff --name-only "$BASE_REF...HEAD" 2>/dev/null || true
    fi
    git diff --name-only HEAD 2>/dev/null || true
    git ls-files --others --exclude-standard 2>/dev/null || true
  } | sed '/^$/d' | sort -u
}

CHANGED="$(collect_changed_files)"
FRONTEND_TOUCHED=0
FRONTEND_SRC_TOUCHED=0

if printf '%s\n' "$CHANGED" | grep -Eq '^(frontend/|src/otel_agent/dashboard/frontend_dist/)'; then
  FRONTEND_TOUCHED=1
fi
if printf '%s\n' "$CHANGED" | grep -Eq '^frontend/(src/|public/|index\.html$|package\.json$|package-lock\.json$|vite\.config\.ts$|tsconfig.*\.json$)'; then
  FRONTEND_SRC_TOUCHED=1
fi

# ── 1. iCloud / 同步冲突副本检查（活跃目录阻断，排除历史归档 specs/） ──
check_conflict_copies() {
  local hits
  hits="$(
    find src frontend/src frontend/public frontend/tests tests docs harness skills scripts .github \
      -type f 2>/dev/null \
      | grep -E ' [0-9]+(\.[^/]+)?$' \
      | sort || true
  )"
  if [ -n "$hits" ]; then
    echo "Conflict copy files detected:" >&2
    printf '%s\n' "$hits" | sed 's/^/  /' >&2
    return 1
  fi
  return 0
}

if check_conflict_copies; then
  ok "活跃目录无同步冲突副本文件"
else
  bad "检测到同步冲突副本文件（如 '* 2.*'），请先清理"
fi

# ── 2. 后端单元测试（核心反馈信号；隔离 HOME 防止读写本机 ~/.otel-agent/） ──
run_unit_pytest() {
  local tmp_home rc=0
  local uv_cache="${UV_CACHE_DIR:-$HOME/.cache/uv}"
  local uv_py="${UV_PYTHON_INSTALL_DIR:-$HOME/.local/share/uv/python}"
  tmp_home="$(mktemp -d)"
  HOME="$tmp_home" UV_CACHE_DIR="$uv_cache" UV_PYTHON_INSTALL_DIR="$uv_py" \
    uv run --locked pytest "$@" || rc=$?
  rm -rf "$tmp_home"
  return "$rc"
}

run_fast_pytest() {
  local py_changed fallback=0 targets=() f stem candidate
  py_changed="$(printf '%s\n' "$CHANGED" | grep -E '^(src/otel_agent/|tests/|pyproject\.toml$|hatch_build\.py$)' || true)"
  if [ -z "$py_changed" ]; then
    skip "pytest（--fast 模式且无 Python 改动）"
    return 2
  fi

  while IFS= read -r f; do
    [ -n "$f" ] || continue
    case "$f" in
      tests/test_*.py)
        [ -f "$f" ] && targets+=("$f")
        ;;
      tests/conftest.py|pyproject.toml|src/otel_agent/config.py|src/otel_agent/models.py|src/otel_agent/server.py|src/otel_agent/db_compat.py)
        fallback=1
        ;;
      hatch_build.py)
        targets+=("tests/test_hatch_build.py")
        ;;
      src/otel_agent/commands/*.py)
        stem="$(basename "$f" .py)"
        candidate="tests/test_${stem%_cmd}.py"
        if [ -f "$candidate" ]; then
          targets+=("$candidate")
        else
          targets+=("tests/test_cli.py")
        fi
        ;;
      src/otel_agent/dashboard/*.py)
        stem="$(basename "$f" .py)"
        candidate="tests/test_${stem}.py"
        if [ -f "$candidate" ]; then
          targets+=("$candidate")
        else
          targets+=("tests/test_dashboard.py" "tests/test_dashboard_debug.py")
        fi
        ;;
      src/otel_agent/storage/*.py)
        targets+=("tests/test_logger.py" "tests/test_usage_metrics.py" "tests/test_sessions.py")
        ;;
      src/otel_agent/*.py)
        stem="$(basename "$f" .py)"
        candidate="tests/test_${stem}.py"
        if [ -f "$candidate" ]; then
          targets+=("$candidate")
        else
          fallback=1
        fi
        ;;
    esac
  done <<EOF
$py_changed
EOF

  if [ "$fallback" -eq 1 ] || [ "${#targets[@]}" -eq 0 ]; then
    run_unit_pytest tests/ -q -m "not integration"
  else
    local dedup=()
    while IFS= read -r f; do
      [ -n "$f" ] && dedup+=("$f")
    done <<EOF
$(printf '%s\n' "${targets[@]}" | sort -u)
EOF
    echo "Fast pytest targets: ${dedup[*]}"
    run_unit_pytest "${dedup[@]}" -q -m "not integration"
  fi
}

if [ "$MODE" = "fast" ]; then
  rc=0
  run_fast_pytest || rc=$?
  if [ "$rc" -eq 0 ]; then
    ok "pytest 快速单元测试"
  elif [ "$rc" -ne 2 ]; then
    bad "pytest 快速单元测试"
  fi
else
  if run_unit_pytest tests/ -q -m "not integration"; then
    ok "pytest 全量单元测试"
  else
    bad "pytest 全量单元测试"
  fi
fi

# ── 3. Dashboard frontend_dist 结构与同步门禁 ───────────────────
check_frontend_dist_integrity() {
  local dist_dir="src/otel_agent/dashboard/frontend_dist"
  if [ ! -f "$dist_dir/index.html" ]; then
    echo "Missing $dist_dir/index.html" >&2
    return 1
  fi
  uv run --locked python - "$dist_dir" <<'PY'
import re
import sys
from pathlib import Path

dist = Path(sys.argv[1])
html = (dist / "index.html").read_text(encoding="utf-8")
refs = re.findall(r'(?:src|href)=["\'](/assets/[^"\']+)["\']', html)
if not refs:
    print("No /assets/ references found in frontend_dist/index.html", file=sys.stderr)
    sys.exit(1)
missing = [r for r in refs if not (dist / r.lstrip("/")).is_file()]
if missing:
    print(f"Missing assets referenced by index.html: {missing}", file=sys.stderr)
    sys.exit(1)
PY
}

if check_frontend_dist_integrity; then
  ok "frontend_dist 结构与资源引用完整"
else
  bad "frontend_dist 缺少 index.html 或引用的静态资源（运行 bash harness/sync-frontend.sh）"
fi

if [ "$FRONTEND_SRC_TOUCHED" -eq 1 ]; then
  if printf '%s\n' "$CHANGED" | grep -q '^src/otel_agent/dashboard/frontend_dist/'; then
    ok "frontend_dist 已随 frontend/ 源码同步更新"
  else
    bad "改动了 frontend/ 源码但未更新 src/otel_agent/dashboard/frontend_dist/（运行 bash harness/sync-frontend.sh）"
  fi
fi

# ── 4. 前端测试、TypeScript 类型检查与 lint ─────────────────────
RUN_FRONTEND=0
if [ "$MODE" = "all" ] || [ "$MODE" = "release" ] || [ "$FRONTEND_TOUCHED" -eq 1 ]; then
  RUN_FRONTEND=1
fi

if [ "$RUN_FRONTEND" -eq 1 ]; then
  if (cd frontend && npm test); then
    ok "前端单元测试 (node --test)"
  else
    bad "前端单元测试 (node --test)"
  fi

  if (cd frontend && npm run lint); then
    ok "前端 lint (oxlint)"
  else
    bad "前端 lint (oxlint)"
  fi

  if (cd frontend && npx tsc -b); then
    ok "前端类型检查 (tsc -b)"
  else
    bad "前端类型检查 (tsc -b)"
  fi
else
  skip "前端检查（未改动 frontend/；传入 --all 或 --release 强制执行）"
fi

# ── 5. Documented Solutions Frontmatter & INDEX 一致性检查 ──────
if uv run --locked python harness/gen_solutions_index.py --check; then
  ok "docs/solutions frontmatter 与 INDEX.md 一致"
else
  bad "docs/solutions frontmatter 校验失败或 INDEX.md 过期（运行 uv run --locked python harness/gen_solutions_index.py）"
fi

# ── 6. 发布前门禁（--release）：前端构建 + wheel 打包与 CLI 入口 ──
if [ "$MODE" = "release" ]; then
  if (cd frontend && npm run build); then
    ok "前端生产构建 (npm run build)"
  else
    bad "前端生产构建 (npm run build)"
  fi

  verify_wheel_release() {
    local tmpdir wheel
    tmpdir="$(mktemp -d)"
    trap 'rm -rf "$tmpdir"' RETURN

    if ! uv build --wheel --offline --out-dir "$tmpdir" >/dev/null 2>&1; then
      uv build --wheel --out-dir "$tmpdir"
    fi

    wheel="$(find "$tmpdir" -maxdepth 1 -name '*.whl' | head -n 1)"
    if [ -z "$wheel" ]; then
      echo "No wheel generated in $tmpdir" >&2
      return 1
    fi

    uv run --locked python - "$wheel" <<'PY'
import re
import sys
import zipfile

wheel = sys.argv[1]
with zipfile.ZipFile(wheel) as zf:
    names = zf.namelist()

required = ("otel_agent/cli.py", "otel_agent/dashboard/frontend_dist/index.html")
missing = [p for p in required if p not in names]
if missing:
    print(f"Wheel missing required files: {missing}", file=sys.stderr)
    sys.exit(1)

conflicts = [n for n in names if re.search(r" [0-9]+(\.[^/]+)?$", n)]
if conflicts:
    print(f"Wheel contains conflict copy files: {conflicts}", file=sys.stderr)
    sys.exit(1)
PY

    PYTHONPATH="$wheel" uv run --locked python -m otel_agent --help >/dev/null
  }

  if verify_wheel_release; then
    ok "wheel 打包、frontend_dist 打包与 CLI 入口校验"
  else
    bad "wheel 打包或 CLI 入口校验失败"
  fi
fi

# ── 7. 可选：integration 测试 ───────────────────────────────────
if [ "$RUN_INTEGRATION" -eq 1 ]; then
  if uv run --locked pytest tests/ -q -m "integration"; then
    ok "pytest integration"
  else
    bad "pytest integration"
  fi
fi

exit "$fail"
