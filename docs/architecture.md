# otel-agent 架构总览

本文件提供单仓代码分层、核心数据流、运行态文件与边界约束，供跨模块任务、方案设计与故障定位前馈使用。领域术语见 [CONCEPTS.md](../CONCEPTS.md)，高频陷阱见 [docs/pitfalls.md](pitfalls.md)，具体实现以源码与测试为准。

## 1. 整体架构与数据流

```mermaid
flowchart TB
  client["LLM / Agent Client<br/>OpenAI · Anthropic · Responses"]
  browser["Browser<br/>Dashboard SPA"]
  cli["otel-agent CLI<br/>proxy · dashboard · auth · doctor · update"]

  subgraph proxy["Proxy Gateway (FastAPI · 默认 :45638)"]
    v1["/v1/* 原生代理入口<br/>server.py · router.py"]
    compat["协议转换与流式捕获<br/>converter.py · responses_compat.py<br/>openai_params.py · stream_capture.py"]
    caps["模型目录与能力元数据<br/>model_capabilities.py"]
    auth["凭据与轮换<br/>auth_vault.py · rotator.py<br/>xai_oauth.py · codex_oauth.py · cursor_sidecar.py"]
    dashApi["Dashboard API & SPA<br/>dashboard/api.py · routes.py · spa.py"]
    analysis["只读分析<br/>sessions.py · waste.py<br/>usage_series.py · tool_evaluation.py"]
  end

  subgraph state["本机运行态 (~/.otel-agent/)"]
    cfg["config.yaml"]
    vault["auth.json (Sidecar Auth Vault)"]
    db[("telemetry.sqlite (WAL)")]
    journal["lifecycle.jsonl + lifecycle-crash.log"]
    pids["proxy.pid / dashboard.pid / cursor-sidecar.pid"]
  end

  upstream["上游 LLM Provider<br/>OpenAI · Anthropic · xAI · Codex · OpenRouter"]

  client -->|/v1/chat/completions<br/>/v1/messages · /v1/responses · /v1/models| v1
  browser -->|HTTP /api/* & SPA 静态资源| dashApi
  browser -->|Debug 原生单轮委托 /v1/*| v1
  v1 --> compat --> upstream
  v1 --> auth --> vault
  v1 --> caps
  v1 -->|异步/结构化遥测写入| db
  dashApi --> analysis --> db
  cli -->|启停 / 诊断 / 自更新| pids
  cli -->|读取诊断| journal
  proxy -->|热重载配置| cfg
  proxy -->|启动/心跳/退出事件| journal
```

## 2. 模块分层与职责

| 层 | 目录 / 文件 | 核心职责 | 边界与依赖方向 |
| --- | --- | --- | --- |
| **Gateway 入口与路由** | `src/otel_agent/server.py`, `router.py`, `provider_utils.py`, `models.py` | 创建 FastAPI 应用，按配置与模型前缀解析 provider，暴露 `/v1/*`、`/health` 与 `/api/debug/models` | 协议判定按 `serves_only_responses` → `api_format` → Chat，不凭模型名猜测 |
| **协议转换与流式捕获** | `converter.py`, `responses_compat.py`, `openai_params.py`, `stream_capture.py`, `model_capabilities.py` | OpenAI ↔ Anthropic 互转、Responses Chat Compat 翻译、SSE/JSON 流式捕获与 OpenRouter 能力回填 | `Responses Chat Compat` 翻译路径与 `Codex Grant` 直通路径互不复用适配逻辑 |
| **凭据与认证** | `auth_vault.py`, `rotator.py`, `xai_oauth.py`, `xai_errors.py`, `codex_oauth.py`, `cursor_sidecar.py` | API Key 轮换、Sidecar Auth Vault 读写与 OAuth 刷新 | OAuth 刷新只写 `auth.json`，不写 `config.yaml`；Codex refresh 严格单写者 |
| **遥测存储与分析** | `storage/base.py`, `storage/sqlite.py`, `logger.py`, `body_elide.py`, `sessions.py`, `waste.py`, `usage_series.py`, `tool_evaluation.py` | SQLite WAL 持久化、正文裁剪、Agent Session 归组、浪费规则与 24h 工具失败评估 | 汇总/列表查询走覆盖索引避开正文列；只读分析用独立只读连接，不改写遥测 |
| **Dashboard 后端** | `src/otel_agent/dashboard/{api,routes,server,spa,render,message_parser}.py` | `/api/*` 数据接口、消息结构化渲染与 `frontend_dist` SPA 静态托管 | SPA fallback 绝不拦截 `/v1/*` 和 `/api/*` |
| **Dashboard 前端** | `frontend/src/**` → 构建同步至 `src/otel_agent/dashboard/frontend_dist/` | React 19 + Vite + TypeScript SPA（请求列表/详情轨迹、会话、用量、Debug、工具评估） | 不直接接触上游 provider 凭据；改动后经 `harness/sync-frontend.sh` 同步打包产物 |
| **CLI 与守护进程** | `cli.py`, `commands/*.py`, `config.py`, `process.py`, `lifecycle.py`, `viewer.py` | 命令行入口、后台进程 PID/日志管理、`lifecycle.jsonl` 记录、`doctor` 与 `update` | 各守护进程维护独立 PID 文件；生命周期记录写入失败永不阻塞主进程 |

## 3. Proxy 与 Dashboard 两种运行模式

1. **默认模式（Proxy 内嵌 Dashboard）**：`otel-agent proxy` 在默认 `:45638` 同时提供 `/v1/*` 网关、`/api/*` 与 SPA 页面。此时运行 `otel-agent dashboard` 会直接提示改用 Proxy 地址，不重复占端口。
2. **独立 Dashboard 模式**：仅在 Proxy 未运行时由 `otel-agent dashboard` 启动（`dashboard/server.py`），直接读取本地 SQLite；如通过代理参数关联远端代理，特定分析/转发接口（如 `POST /api/tool-evaluation`）可按配置转发。

## 4. 打包与本机分发链路

```text
frontend/src/**
   ──(bash harness/sync-frontend.sh)──► src/otel_agent/dashboard/frontend_dist/  [Git 跟踪]
   ──(hatch_build.py · uv build)──────► wheel (优先保留已提交的 frontend_dist)
   ──(uv tool install --force .)──────► ~/.local/bin/otel-agent
   ──(otel-agent proxy restart)───────► 本机 :45638 生效
```

详细操作与环境锁定见 [harness/ENV.md](../harness/ENV.md)。
