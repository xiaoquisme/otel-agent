# 踩坑记录

记录 `otel-agent` 已确认、值得后续开发与排障直接规避的高频陷阱。新增前先查重；禁止写入真实 API Key、OAuth 令牌或敏感正文。更深度的设计背景与历史解法见 [docs/solutions/INDEX.md](solutions/INDEX.md)。

## 记录格式

- **适用范围与触发条件：**
- **原因与证据：**
- **处理或规避方式：**
- **相关入口：**

---

## 1. Dashboard 改完前端后本机 `:45638` 仍显示旧界面

- **适用范围与触发条件：** 修改 `frontend/` 后直接重启代理，或只执行 `npm run build` / `uv tool install --force .` 之一。
- **原因与证据：** 本机 `:45638` 运行的是 `uv tool install` 安装的包而非仓库目录；且 `hatch_build.py` 在已提交的 `src/otel_agent/dashboard/frontend_dist/index.html` 存在时会优先保留它，故意忽略 gitignored 的 `frontend/dist/`。安装而不重启也仍会服务旧进程。
- **处理或规避方式：** 统一走 `bash harness/sync-frontend.sh` → `bash harness/checks.sh --release` → `uv tool install --force .` → `otel-agent proxy restart` → `bash harness/smoke.sh`。
- **相关入口：** [hatch_build.py](../hatch_build.py)、[harness/sync-frontend.sh](../harness/sync-frontend.sh)、[harness/smoke.sh](../harness/smoke.sh)

## 2. iCloud Drive 工作区同步产生 `* 2.*` 冲突副本污染打包产物

- **适用范围与触发条件：** 仓库位于 macOS iCloud Drive（`com~apple~CloudDocs`）且多设备/并发写入构建产物时。
- **原因与证据：** iCloud 会在目录内生成 `index 2.html`、`favicon 2.svg`、`index-xxx 2.css` 等未跟踪副本。如果出现在 `src/otel_agent/dashboard/frontend_dist/`，会被 Hatch 一起打进 wheel。
- **处理或规避方式：** `harness/checks.sh` 和 `harness/sync-frontend.sh` 会扫描活跃目录并阻断 `* [0-9].*` 文件；提交或打包前检查 `git status`，切勿误提交冲突副本。
- **相关入口：** [harness/checks.sh](../harness/checks.sh)、[harness/sync-frontend.sh](../harness/sync-frontend.sh)

## 3. macOS 下 `.pth` 被标 `UF_HIDDEN` 导致 `uv run otel-agent` 找不到包

- **适用范围与触发条件：** macOS + Python 3.12 环境（尤其在 iCloud Drive 下），运行 `uv run otel-agent` 报 `ModuleNotFoundError: No module named 'otel_agent'`，但 `pytest` 却正常通过。
- **原因与证据：** Python 3.12 的 `site.py` 会跳过带 `UF_HIDDEN` 标志的 `.pth` 文件（`.venv/lib/python*/site-packages/_editable_impl_otel_agent.pth`）；`pytest` 因 `pyproject.toml` 配了 `pythonpath = ["src"]` 所以不受影响。
- **处理或规避方式：** 执行 `chflags nohidden .venv/lib/python*/site-packages/_editable_impl_otel_agent.pth` 或 `uv sync --locked --reinstall-package otel-agent`；打包验收统一通过 `harness/checks.sh --release` 直接验证生成的 wheel。
- **相关入口：** [harness/ENV.md](../harness/ENV.md)、[harness/checks.sh](../harness/checks.sh)

## 4. 单元测试若未隔离 `HOME` 会读写本机真实 `~/.otel-agent/`

- **适用范围与触发条件：** 在沙箱环境或本机运行着常驻代理时直接跑 `pytest`（尤其 `test_cli.py`、`test_proxy.py`）。
- **原因与证据：** `process.py` 默认读取 `Path.home() / ".otel-agent/proxy.pid"` 等状态文件；未隔离 `HOME` 时，既可能触发沙箱 `PermissionError`，也可能受本机真实进程状态干扰。
- **处理或规避方式：** 默认通过 `bash harness/checks.sh`（自动为单测注入临时 `HOME` 并保留 `UV_CACHE_DIR` / `UV_PYTHON_INSTALL_DIR`）执行；新增单测应使用 `tmp_path` 与 `monkeypatch` 隔离用户目录。
- **相关入口：** [harness/checks.sh](../harness/checks.sh)、[src/otel_agent/process.py](../src/otel_agent/process.py)

## 5. Codex Grant 刷新令牌是一次性单写者链

- **适用范围与触发条件：** 两个进程同时刷新同一份 `Codex Grant`，或刷新后仍试图用旧 CLI 副本里的旧 refresh token。
- **原因与证据：** ChatGPT Plus / Codex OAuth refresh token 每次刷新即轮换且一次性失效，提交已被消费的 token 会导致整条 grant 家族吊销。
- **处理或规避方式：** OAuth 刷新只写 `~/.otel-agent/auth.json`（不改 `config.yaml`），且仅在可能写入时获取 vault 锁，保证单写者语义。
- **相关入口：** [CONCEPTS.md](../CONCEPTS.md)、[src/otel_agent/codex_oauth.py](../src/otel_agent/codex_oauth.py)、[src/otel_agent/auth_vault.py](../src/otel_agent/auth_vault.py)

## 6. `config.yaml` 同秒内修改可能跳过基于整秒 `mtime` 的热重载

- **适用范围与触发条件：** 脚本或测试在同一秒内连续覆盖写入 `config.yaml` 后立即发请求。
- **原因与证据：** 仅比较 `st_mtime`（秒级或低精度文件系统）会误判文件未变化，导致代理继续沿用旧配置。
- **处理或规避方式：** 配置变更检测结合更高精度元数据/指纹判断，不在热重载逻辑里退化为单纯 `int(mtime)` 比较。
- **相关入口：** [docs/solutions/runtime-errors/config-reload-same-timestamp.md](solutions/runtime-errors/config-reload-same-timestamp.md)、[src/otel_agent/config.py](../src/otel_agent/config.py)

## 7. Dashboard 列表/统计查询不可扫描大体积正文列，且禁止恢复 SSE 轮询

- **适用范围与触发条件：** 在 `/api/sessions`、`/api/usage` 等高频汇总接口新增字段，或为了“实时刷新”重新加入 SSE 定时查库。
- **原因与证据：** `request_body` / `response_body` 单行可达数百 KB，未走覆盖索引会导致 SQLite 扫全表变慢；早期 SSE 轮询曾持续制造数据库读压力并导致测试不稳定。
- **处理或规避方式：** 汇总与列表查询必须保持覆盖索引；UI 保持按需刷新或显式手动触发的短时流式分析（如 `POST /api/tool-evaluation`）。
- **相关入口：** [remove-sse-polling-db-pressure.md](solutions/performance-issues/remove-sse-polling-db-pressure.md)、[session-list-covering-index.md](solutions/performance-issues/session-list-covering-index.md)、[usage-query-covering-index.md](solutions/performance-issues/usage-query-covering-index.md)

## 8. 流式响应格式检测优先级与 JSON chunk 字符串边界

- **适用范围与触发条件：** 解析包含嵌套字段或被任意切分的 SSE / JSON 流式响应块（如 OpenAI/Anthropic 混用字段、UTF-8 多字节或带转义引号的字符串跨 chunk）。
- **原因与证据：** 朴素格式嗅探或按行/按大括号粗切会把字符串内部符号误判为结构边界，导致模型名或 token usage 丢失。
- **处理或规避方式：** 遵循既有流式解析器的状态机与格式优先级，新增流式协议支持时补充跨边界与嵌套 usage 回归测试。
- **相关入口：** [streaming-format-detection-priority.md](solutions/runtime-errors/streaming-format-detection-priority.md)、[streaming-json-chunk-parser-string-boundary.md](solutions/runtime-errors/streaming-json-chunk-parser-string-boundary.md)
