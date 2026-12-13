# 环境（Environment 子系统）

反馈信号只有在一致的环境下才可信：依赖版本锁定、本地与 CI 复用同一套门禁脚本。

## 后端（Python）

- Python >= 3.10；依赖一律用 **uv** 管理，`uv.lock` 是唯一事实来源，不要手改依赖
- 同步环境：`uv sync --locked`（含 dev 依赖：`pytest`、`build`、`twine`、`requests`）
- 统一验收入口：`bash harness/checks.sh`
  - 快速内循环：`bash harness/checks.sh --fast`
  - 默认完整门禁：`bash harness/checks.sh`
  - 强制全量（含前端）：`bash harness/checks.sh --all`
  - 发布/打包门禁：`bash harness/checks.sh --release`（追加 `uv build` 与 wheel 入口/资源校验）
  - 集成测试：`bash harness/checks.sh --integration`（需外网与真实凭证，默认跳过）

## 前端（Dashboard，`frontend/`）

- Node.js >= 22（前端单测使用 Node 内置 `--experimental-strip-types --test`）+ npm
- 构建链：Vite + TypeScript (`tsc -b && vite build`)；Lint：`oxlint`
- 安装依赖：`cd frontend && npm ci`
- 构建并同步产物：`bash harness/sync-frontend.sh`（同步到已跟踪的 `src/otel_agent/dashboard/frontend_dist/`）

## 本机常驻代理（`:45638`）升级与验收

本机 `:45638` 运行的是 `uv tool install` 安装的包，不是仓库源码目录。任何 CLI/后端/Dashboard 改动要在本机生效时：

```bash
bash harness/sync-frontend.sh        # 仅当改动了 frontend/ 时
bash harness/checks.sh --release     # 先过门禁
uv tool install --force .            # 更新本机 CLI 包
otel-agent proxy restart             # 重启进程（不重启仍服务旧进程）
bash harness/smoke.sh                # 验收 /health、proxy status 与 doctor
```

## 容器与 CI

- CI 门禁：`.github/workflows/ci.yml`（PR 与 `main` 上运行 `bash harness/checks.sh --release --base origin/main`）
- 镜像构建：`.github/workflows/docker-image.yml`（多架构构建 `Dockerfile` 并对 `/health` 做容器冒烟）
- 运行时状态目录：本机 `~/.otel-agent/`（`config.yaml`、`telemetry.sqlite`、`auth.json`、`lifecycle.jsonl`、PID 文件），容器内 `/home/otel/.otel-agent`

## 工作区环境注意（macOS iCloud Drive）

- 仓库若位于 iCloud Drive 同步目录，同步冲突可能产生 `* 2.*` / `* 3.*` 副本文件；`harness/checks.sh` 会阻断活跃目录（含 `frontend_dist/`）中的冲突副本。
- macOS 下 `.venv/lib/python*/site-packages/_editable_impl_otel_agent.pth` 若被标上 `UF_HIDDEN`，会导致 `uv run otel-agent` 报 `ModuleNotFoundError`（而 `pytest` 因 `pythonpath = ["src"]` 不受影响）。若遇到，可用 `chflags nohidden .venv/lib/python*/site-packages/_editable_impl_otel_agent.pth` 或 `uv sync --locked --reinstall-package otel-agent` 恢复。

## 版本与工具锁定

| 项 | 固定方式 |
| --- | --- |
| Python 依赖 | `uv.lock`（`uv sync --locked` / `uv run --locked`） |
| 前端依赖 | `frontend/package-lock.json`（`npm ci`） |
| 前端运行/测试 | Node.js >= 22 |
| 测试默认门禁 | `pytest -m "not integration"` + `frontend` `npm test` / `tsc -b` / `oxlint` |
| 本地与 CI 同源 | `harness/checks.sh` |
