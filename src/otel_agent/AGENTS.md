# 后端开发指南 (`src/otel_agent/`)

本文件定义 Python 网关、认证、遥测存储、CLI 守护进程与 Dashboard 后端的模块入口和行为不变量。仓库级工作流见根 [AGENTS.md](../../AGENTS.md)，系统总览见 [docs/architecture.md](../../docs/architecture.md)。

## 一、行为入口与验收重点

| 要改的行为 | 实现入口 | 验收重点 |
| --- | --- | --- |
| HTTP 网关、路由转发、`/v1/models` | `server.py`, `router.py`, `provider_utils.py`, `models.py`, `model_capabilities.py` | 覆盖多 provider 路由、`/v1/models` 不被 SPA fallback 吞掉、部分 provider 失败时的降级与错误码（502 vs 503） |
| 协议转换、Responses 兼容、流式捕获 | `converter.py`, `responses_compat.py`, `openai_params.py`, `stream_capture.py` | 覆盖 OpenAI ↔ Anthropic 互转、Responses Chat Compat 与 Codex 直通分离、流式 chunk 跨字符串边界与嵌套 usage 捕获 |
| OAuth / Auth Vault / Key 轮换 | `auth_vault.py`, `xai_oauth.py`, `xai_errors.py`, `codex_oauth.py`, `cursor_sidecar.py`, `rotator.py` | 覆盖只写 `auth.json` 不改 `config.yaml`、Codex 单写者锁、脱敏展示与过期刷新路径 |
| SQLite 遥测、正文裁剪、会话/浪费/工具评估 | `storage/base.py`, `storage/sqlite.py`, `db_compat.py`, `logger.py`, `body_elide.py`, `sessions.py`, `waste.py`, `usage_series.py`, `tool_evaluation.py` | 覆盖 WAL 并发、只读连接不改写遥测、覆盖索引不扫大正文、会话根推断与边界/损坏记录 |
| CLI 命令、守护进程、生命周期、自更新 | `cli.py`, `cli_models.py`, `commands/*.py`, `config.py`, `process.py`, `lifecycle.py`, `viewer.py` | 覆盖命令退出码、PID 隔离、`lifecycle.jsonl` 启停与异常退出推断、配置热重载（含同秒修改）、`update` 遵循安装来源 |
| Dashboard 后端 API、渲染、SPA 托管 | `dashboard/api.py`, `dashboard/routes.py`, `dashboard/server.py`, `dashboard/spa.py`, `dashboard/render.py`, `dashboard/message_parser.py` | 覆盖内嵌 Proxy 与独立 `--proxy` 转发双模式、`/api/debug/models` 投影与安全摘要、深链 SPA fallback 不影响 `/v1/*` 和 `/api/*` |
| 打包钩子与前端产物封装 | `../../hatch_build.py` | 运行 `tests/test_hatch_build.py`，确认已提交的 `frontend_dist/` 优先于残留 `frontend/dist/` |

## 二、需要保持的行为（不变量）

1. **协议不靠模型名猜测**：路由与 Debug 端点选择顺序固定为 `serves_only_responses(provider)` → `api_format == "anthropic"` → Chat Completions。`Responses Chat Compat`（翻译路径）与 `Codex Grant`（直通 Responses）禁止混用适配逻辑。
2. **凭据边界与脱敏**：
   - OAuth 刷新只写 `~/.otel-agent/auth.json`，不得修改 `config.yaml`。
   - `Codex Grant` refresh token 为一次性轮换，严格单写者且仅在可能写入时持锁。
   - 错误摘要、日志、`/api/debug/models` 告警及测试夹具严禁输出真实 API Key、Bearer 或原始条目敏感正文。
3. **存储与查询性能**：
   - SQLite 使用 WAL；统计/会话列表查询保持走覆盖索引，避免读取大体积 `request_body` / `response_body`。
   - 分析与评估（如 `tool_evaluation`）使用独立只读连接，不新增任务表、不改写遥测数据，客户端断开即停止迭代。
   - 已彻底移除 Dashboard SSE 轮询（见 [remove-sse-polling-db-pressure.md](../../docs/solutions/performance-issues/remove-sse-polling-db-pressure.md)），禁止回退引入后台轮询。
4. **进程与生命周期诊断**：
   - `proxy` 与 `dashboard` 维护各自 PID 文件，不互相误判已运行。
   - `~/.otel-agent/lifecycle.jsonl` 仅追加单行 JSON 并 `flush`，写入失败绝不抛异常阻断网关启动/退出；后台子进程固定 `PYTHONUNBUFFERED=1`。
   - `config.yaml` 热重载不能仅依赖整秒 `mtime` 比较，须防同秒修改漏重载。
5. **Model Capability Metadata**：仅来自上游透传或 OpenRouter 公开目录回填（缺失即省略），绝不猜测、不写 0、不要求手工配置。

## 三、测试与最小验证

- 为新增行为编写面向调用方可观察结果的测试；修改已有行为时同步更新断言；不为凑覆盖率水测试。
- 不要把关键上游错误/接口约束 mock 成恒定成功而漏测失败分支。
- 局部验证：`uv run --locked pytest tests/test_<module>.py -q`
- 快速内循环：`bash harness/checks.sh --fast`
- 完整门禁：`bash harness/checks.sh`（涉及 CLI 入口或打包时用 `--release`）
