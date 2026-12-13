---
name: otel-agent-ship-local
description: Safely build, sync frontend_dist, run release checks, install otel-agent via uv tool, restart the local proxy daemon on :45638, and run smoke verification. Use when deploying local repo changes to the running otel-agent CLI/proxy.
---

# Ship Local otel-agent Instance

将当前仓库改动安全地安装并生效到本机 `uv tool` 托管的 `otel-agent` 常驻代理（默认 `:45638`），避免 Dashboard `frontend_dist` landmine 与安装未重启陷阱。

## 前置检查

1. 确认当前位于 `otel-agent` 仓库根目录，并查看 `git status --short`：
   - 核对是否存在未预期脏文件或 `* 2.*` 等同步冲突副本；若有，先处理再继续。
2. 仅在用户明确要求更新本机运行中的 `otel-agent` 时执行安装与重启步骤；若用户只要求仓库改动与测试，止步于第 2 步门禁并明确说明未更新本机安装。

## 执行步骤

### 1. 同步前端产物（仅当改动涉及 `frontend/` 时）

```bash
bash harness/sync-frontend.sh
```

确认 `src/otel_agent/dashboard/frontend_dist/` 已更新且无冲突副本。

### 2. 运行发布前门禁

```bash
bash harness/checks.sh --release
```

任何失败项必须先修复并重跑至全部 `PASS`，不得跳过。

### 3. 安装本机 CLI 并重启代理

```bash
uv tool install --force .
otel-agent proxy restart
```

> 仅安装不重启会导致 `:45638` 继续由旧进程提供服务。

### 4. 本机冒烟验收

```bash
bash harness/smoke.sh
```

核对输出：
- `otel-agent` 二进制路径指向本机工具安装目录
- `otel-agent proxy status` 报告运行中且 PID 已更新
- `GET http://127.0.0.1:45638/health` 返回 200
- `otel-agent doctor` 无新增异常

## 交付报告

汇报时清晰区分两类结果：
- **仓库门禁**：`bash harness/checks.sh --release` 结果（含前后端测试与 wheel 校验）。
- **本机生效**：是否已执行 `uv tool install --force .` + `otel-agent proxy restart` + `bash harness/smoke.sh` 及实测输出。
