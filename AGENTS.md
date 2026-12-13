# otel-agent 开发指南

本文件只定义仓库级上下文路由、强制规则与工程工作流，不承载模块实现百科。修改子目录前，继续读取对应子目录的 `AGENTS.md`；规则冲突时以更近的文件为准。

## 一、权威来源与知识地图

- **源码与测试**决定当前行为；历史 `specs/` 仅作归档参考，不代表当前实现。
- [CONCEPTS.md](CONCEPTS.md)：领域词汇唯一权威（Sidecar Auth Vault、Codex Grant、Responses Chat Compat、Agent Session、Lifecycle Journal 等）。命名或写文档前先对齐，新术语写入此处。
- [docs/architecture.md](docs/architecture.md)：单仓模块分层、数据流、依赖方向与 Proxy/Dashboard 运行模式边界。
- [docs/pitfalls.md](docs/pitfalls.md)：高频硬坑快查表（打包 landmine、iCloud 冲突副本、OAuth 单写者、SQLite 性能等）。
- [docs/solutions/INDEX.md](docs/solutions/INDEX.md)：已沉淀的架构模式与问题解法总索引（由 `harness/gen_solutions_index.py` 生成并校验）。
- [harness/ENV.md](harness/ENV.md)：Python/Node 依赖锁定、运行态文件、本机 `:45638` 升级协议与环境注意事项。

## 二、强制子目录规则

- 修改 `src/otel_agent/**` 或 `tests/**` 前，必读 [src/otel_agent/AGENTS.md](src/otel_agent/AGENTS.md)。
- 修改 `frontend/**` 或 `src/otel_agent/dashboard/frontend_dist/**` 前，必读 [frontend/AGENTS.md](frontend/AGENTS.md)。
- 跨前后端改动须同时读取两份。

## 三、上下文路由

| 任务类型 | 首选上下文 | 最小验收入口 |
| --- | --- | --- |
| 网关转发 / 协议转换 / 流式捕获 / 模型能力 | [src/otel_agent/AGENTS.md](src/otel_agent/AGENTS.md) + [CONCEPTS.md](CONCEPTS.md) | `uv run --locked pytest tests/test_server.py tests/test_converter.py tests/test_responses_compat.py tests/test_stream_capture.py` |
| OAuth / Auth Vault / Key 轮换 | [src/otel_agent/AGENTS.md](src/otel_agent/AGENTS.md) + [docs/pitfalls.md](docs/pitfalls.md) | `uv run --locked pytest tests/test_auth_vault.py tests/test_xai_oauth.py tests/test_codex_oauth.py tests/test_rotator.py` |
| SQLite 遥测 / 会话轨迹 / 浪费检测 / 工具评估 | [src/otel_agent/AGENTS.md](src/otel_agent/AGENTS.md) + [docs/solutions/INDEX.md](docs/solutions/INDEX.md) | `uv run --locked pytest tests/test_logger.py tests/test_sessions.py tests/test_waste.py tests/test_usage_metrics.py tests/test_tool_evaluation.py` |
| CLI / 守护进程 / 生命周期 / 自更新 | [src/otel_agent/AGENTS.md](src/otel_agent/AGENTS.md) + [docs/solutions/conventions/gateway-lifecycle-journal.md](docs/solutions/conventions/gateway-lifecycle-journal.md) | `uv run --locked pytest tests/test_cli.py tests/test_proxy.py tests/test_lifecycle.py tests/test_update.py` |
| Dashboard 后端 API 与 SPA 托管 | [src/otel_agent/AGENTS.md](src/otel_agent/AGENTS.md) + [frontend/AGENTS.md](frontend/AGENTS.md) | `uv run --locked pytest tests/test_dashboard.py tests/test_dashboard_debug.py` |
| Dashboard 前端 UI / 打包产物 | [frontend/AGENTS.md](frontend/AGENTS.md) + [docs/pitfalls.md](docs/pitfalls.md) | `cd frontend && npm test && npm run lint && npx tsc -b` + `bash harness/sync-frontend.sh` |
| 跨模块架构 / 新需求 / 复杂排障 | [docs/architecture.md](docs/architecture.md) + [docs/pitfalls.md](docs/pitfalls.md) + [docs/solutions/INDEX.md](docs/solutions/INDEX.md) | `bash harness/checks.sh` |

## 四、Dev Workflow Harness（操控循环）

按任务规模选择对应路径，所有任务最终都须通过计算型门禁：

- **Trivial（1–2 文件、无行为/契约变更）**：直接实现 → 最小验证 → `bash harness/checks.sh --fast`。
- **Bug**：先基于源码/日志/复现定位完整因果链（含 `file:line` 证据）；复杂 Bug 将根因与验收记录落盘到 `docs/bugfix/YYYY-MM-DD-<slug>.md`；确认修复范围后测试先行修复 → `bash harness/checks.sh`。
- **Feature / 跨模块重构**：先在 `docs/plans/YYYY-MM-DD-<slug>-plan.md` 输出可验收的分步计划（外层 PDCA），确认后再逐项实施；每步通过后再进下一步 → 最终跑 `bash harness/checks.sh`（涉及前端/打包/CLI 入口时跑 `--release`）。

### 操控循环 7 步
1. **【前馈】开工条件**：按路由表读取子目录 `AGENTS.md`、`CONCEPTS.md`、`docs/pitfalls.md` 及相关 `docs/solutions/`；缺少会改变实现的外部约束或目标时列出缺项并停下确认，不得臆造 API 或行为。
2. **【前馈】实现约束**：严守子目录 `AGENTS.md` 的行为不变量与下方 Dashboard CLI landmine。
3. **【行动】** 按计划小步实现，同步补充验证调用方可观察结果的测试。
4. **【反馈·推断型】自检**：改动与既有分层一致、未破坏已沉淀的约定、错误处理覆盖已知边界，且文档/注释/README 与实现一致。
5. **【反馈·计算型】** `bash harness/checks.sh`（打包/发布路径用 `--release`）全绿才算完成。
6. **【调整】** 失败则从首个失败点修复并重跑 3–5；连续失败说明方案有问题，回到步骤 1 修订计划。
7. **【状态】** 新模式或坑沉淀到 `docs/solutions/<分类>/`（YAML frontmatter 必填 `module`/`problem_type`/`tags`）或 `docs/pitfalls.md`，更新后运行 `uv run --locked python harness/gen_solutions_index.py` 刷新索引；新增领域术语同步更新 `CONCEPTS.md`。

## 五、任务文档存放与一致性

- `docs/plans/`：需求方案与实施计划（先保存再展示链接）。
- `docs/bugfix/`：复杂 Bug 根因分析、复现证据与验收记录。
- `docs/solutions/<category>/`：可复用的架构模式、约定与排障沉淀。
- `docs/pitfalls.md`：高频硬坑快查；新增前先查重，禁止写入真实凭据或敏感信息。
- 行为变更时同步更新受影响的 README、注释与文档；已有权威文档涵盖的内容直接链接，不复制第二份。

## 六、交付、清理与 Dashboard CLI Landmine

- **Dashboard CLI landmine**：本机 `:45638` 运行的是 `uv tool install` 安装的包，不是仓库目录。前端改动后必须依次执行：
  1. `bash harness/sync-frontend.sh`（同步提交 `src/otel_agent/dashboard/frontend_dist/`；`hatch_build.py` 优先保留已提交的 `frontend_dist`，忽略残留 `frontend/dist`）
  2. `bash harness/checks.sh --release`
  3. 仅在需要更新本机运行实例时：`uv tool install --force . && otel-agent proxy restart && bash harness/smoke.sh`（安装而不重启仍服务旧进程）
- **交付卫生**：提交只包含本次任务文件，不顺带提交未授权脏文件或 iCloud 冲突副本（`* 2.*`）。交付时区分「仓库门禁结果」与「本机实机升级验收结果」。PR 合并后按需清理已合并的本地任务分支与临时 worktree。

## 七、项目 Skills

项目专属 skill 列表见 [skills/skill-map.md](skills/skill-map.md)。链接到当前 coding agent：

```bash
./scripts/setup-skills.sh --status
./scripts/setup-skills.sh --client codex   # 支持 claude|codex|hermes|cursor|pi|agents
```
