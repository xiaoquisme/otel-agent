# otel-agent Harness 设计与实施计划

> 设计目标：参考 `~/workspace/agentos` 的分层上下文路由、四视角知识体系、行为不变量与分级门禁实践，结合 `otel-agent` 单仓库（Python Gateway/CLI + SQLite + React/Vite Dashboard + `uv tool` 本机常驻代理）的特点，将现有 `AGENTS.md` + `harness/` 升级为完整、低摩擦、可自动验收的 Agent Engineering Harness。

---

## 1. 现状诊断与参考映射

### 1.1 当前仓库已有基础与真实缺口

| 维度 | 当前状态 | 发现的缺口 |
| --- | --- | --- |
| 入口路由 | 根 `AGENTS.md`（65 行）含 7 步操控循环和 `frontend_dist` landmine | 头部仍残留 7 月的过时 `SPECKIT` 块（指向 `specs/020-dashboard-usage-metrics/plan.md`）；缺少任务→模块→验收重点路由；缺少后端/前端子目录 `AGENTS.md` |
| 知识体系 | `CONCEPTS.md`（10 个核心概念，维护良好）；`docs/solutions/`（28 篇带 YAML frontmatter 的沉淀）；`docs/plans/`（29 篇） | 缺少系统架构与依赖边界总览（`docs/architecture.md`）；`docs/solutions/` 无索引，Agent 开工难快速命中；缺少高频硬坑快查（`docs/pitfalls.md`）与 `docs/bugfix/` 规范 |
| 计算门禁 | `harness/checks.sh` + `harness/ENV.md` | 1) 仅用 `git diff HEAD` 检测前端改动，漏掉 untracked 文件和已提交到分支的变更<br>2) **未运行 `frontend` 单测（`npm test`）和 TypeScript 类型检查（`tsc -b`）**<br>3) 未检测 `frontend_dist` 与 `frontend/dist` 实际一致性，也未拦截 iCloud 冲突副本（当前工作区已有 `index 2.html`、`favicon 2.svg` 等残留）<br>4) 缺少 `--fast` 快速内循环与 `--release` 打包/CLI 入口验收<br>5) 无 `frontend_dist` 一键同步脚本和本机发版 smoke 脚本 |
| CI 闭环 | `.github/workflows/docker-image.yml` 仅构建镜像并 curl `/health` | **PR 上没有跑 pytest、前端单测、lint、typecheck 或 `frontend_dist` 一致性检查** |
| 工作流 Skills | 启用了全局 `compound-engineering` 插件（`ce-*`） | 无项目专属的本地发版（build/sync/install/restart/smoke）与文档漂移校准闭环 |

### 1.2 从 `~/workspace/agentos` 借鉴什么、裁剪什么

| `~/workspace/agentos` 实践 | 来源 | 在 `otel-agent` 的落位 |
| --- | --- | --- |
| 根 `AGENTS.md` 只做路由与强制规则，局部规则下沉到子目录 `AGENTS.md` | `agentos/AGENTS.md`、`agentos_studio_frontend/AGENTS.md` | 根 `AGENTS.md` + `src/otel_agent/AGENTS.md` + `frontend/AGENTS.md` |
| 「要改的行为 \| 实现入口 \| 验收重点」表 + 「需要保持的行为」硬不变量 | `agentos-api-doc-cli/AGENTS.md`、`agent_loom/AGENTS.md` | 落地到 `src/otel_agent/AGENTS.md` 与 `frontend/AGENTS.md` |
| 四视角知识分层（路由 / 架构 / 领域术语 / 踩坑与方案） | `agentos_studio_frontend/AGENTS.md`、`docs/pitfalls.md` | `AGENTS.md` + `docs/architecture.md` + `CONCEPTS.md` + `docs/pitfalls.md` + `docs/solutions/INDEX.md` |
| 任务文档落位与 Bug/Feature 分流门禁 | `agentos/AGENTS.md` | `docs/plans/`、`docs/bugfix/`、`docs/solutions/`；Bug 先证据定位，Feature 先方案确认 |
| 分级质量门禁（局部快速验证 vs 完整门禁 vs 打包验收） | `repo-code-style-and-quality-gates.md`、`agentos-api-doc-cli` | `harness/checks.sh`（`--fast` / 默认 / `--all` / `--release` / `--integration`）+ `.github/workflows/ci.yml` |
| 项目 Skills 地图 + 跨客户端软链脚本 | `skills/skill-map.md`、`scripts/setup-skills.sh` | **可选 Phase 4**：不复制通用 `ce-*`，仅放 `otel-agent` 专属运维/同步 skill |
| 多仓 `wiki/index.md`、`service-map.md`、K8s `enviroments.md` | `agentos/wiki/`、`docs/enviroments.md` | **刻意裁剪**：`otel-agent` 是单仓工具，改用单份 `docs/architecture.md` + `harness/ENV.md`，避免过度设计 |

---

## 2. 目标目录结构

```text
otel-agent/
├── AGENTS.md                        # [重构] 根路由器：上下文路由、文档落位、工作流门禁、交付与清理
├── CONCEPTS.md                      # [保留] 领域词汇唯一权威
├── src/otel_agent/
│   └── AGENTS.md                    # [新增] 后端模块入口表、协议/存储/凭据/生命周期不变量、最小验证
├── frontend/
│   └── AGENTS.md                    # [新增] 前端组件/页面入口表、样式/测试约束、frontend_dist 同步契约
├── docs/
│   ├── architecture.md              # [新增] 单仓架构图、模块分层、依赖方向、Proxy/Dashboard 双模式边界
│   ├── pitfalls.md                  # [新增] 高频硬坑快查表（适用范围/触发条件/原因/规避）
│   ├── plans/                       # [沿用] 需求方案与实施计划
│   ├── bugfix/                      # [新增] 复杂 Bug 根因分析与验收记录
│   └── solutions/
│       ├── INDEX.md                 # [新增·脚本生成] 按模块/分类/applies_when 汇总 28+ 篇解法
│       └── <category>/*.md          # [沿用] 深度沉淀（YAML frontmatter）
├── harness/
│   ├── ENV.md                       # [升级] Python/Node 版本锁定、运行态文件、本机升级与 iCloud 注意事项
│   ├── checks.sh                    # [升级] 分级计算型门禁（本地与 CI 同源）
│   ├── sync-frontend.sh             # [新增] 构建前端、清理冲突副本并同步到 frontend_dist
│   ├── smoke.sh                     # [新增] 本机 :45638 升级后的健康与诊断冒烟验收
│   └── gen_solutions_index.py       # [新增] 生成并校验 docs/solutions/INDEX.md 与 frontmatter
├── .github/workflows/
│   ├── ci.yml                       # [新增] PR / main 自动运行 harness/checks.sh --all
│   └── docker-image.yml             # [保留] 多架构镜像构建与容器 /health 冒烟
└── skills/                          # [可选 Phase 4] 项目专属 Skills + scripts/setup-skills.sh
    ├── skill-map.md
    ├── otel-agent-ship-local/SKILL.md
    └── otel-agent-doc-sync/SKILL.md
```

---

## 3. 核心设计细则

### 3.1 分层 `AGENTS.md` 与上下文路由

#### 根 `AGENTS.md`（控制在 ~100 行以内，做路由不做百科）
1. **权威来源**：源码与测试决定当前实现；领域术语以 `CONCEPTS.md` 为准；环境与工具锁定见 `harness/ENV.md`。
2. **上下文路由表**：

| 任务类型 | 必读上下文 | 最小验收入口 |
| --- | --- | --- |
| 网关转发 / 协议转换 / 模型能力 | `src/otel_agent/AGENTS.md` + `CONCEPTS.md` | `uv run pytest tests/test_server.py tests/test_converter.py tests/test_responses_compat.py` |
| OAuth / Auth Vault / Key 轮换 | `src/otel_agent/AGENTS.md` + `docs/solutions/architecture-patterns/import-supergrok-oauth-sidecar-vault.md` | `uv run pytest tests/test_auth_vault.py tests/test_xai_oauth.py tests/test_codex_oauth.py tests/test_rotator.py` |
| SQLite 存储 / 会话轨迹 / 浪费检测 / 工具评估 | `src/otel_agent/AGENTS.md` + `docs/solutions/performance-issues/` | `uv run pytest tests/test_sessions.py tests/test_waste.py tests/test_usage_metrics.py tests/test_tool_evaluation.py` |
| CLI / 守护进程 / 生命周期 / 自更新 | `src/otel_agent/AGENTS.md` + `docs/solutions/conventions/` | `uv run pytest tests/test_cli.py tests/test_proxy.py tests/test_lifecycle.py tests/test_update.py` |
| Dashboard API / 前端页面 / 打包产物 | `frontend/AGENTS.md` + `docs/solutions/design-patterns/` | `cd frontend && npm test && npm run lint && npx tsc -b` + `bash harness/sync-frontend.sh` |
| 跨模块 / 架构 / 新需求 / 复杂排障 | `docs/architecture.md` + `docs/pitfalls.md` + `docs/solutions/INDEX.md` | `bash harness/checks.sh` |

3. **强制子目录规则**：修改 `src/otel_agent/**` 前必读 `src/otel_agent/AGENTS.md`；修改 `frontend/**` 前必读 `frontend/AGENTS.md`；跨前后端同时读取两份。
4. **分级工作流（升级原操控循环）**：
   - **Trivial（1–2 文件、无行为/契约变更）**：直接实现 → 最小验证 → `harness/checks.sh --fast`。
   - **Bug**：先基于证据定位因果链（`file:line`）→ 复杂 Bug 落盘到 `docs/bugfix/YYYY-MM-DD-<slug>.md` → 确认范围后测试先行修复 → `harness/checks.sh`。
   - **Feature / 重构**：先在 `docs/plans/YYYY-MM-DD-<slug>-plan.md` 写可验收步骤 → 用户确认后逐步实施 → `harness/checks.sh` 全绿 → 沉淀新模式到 `docs/solutions/` 或 `docs/pitfalls.md`（同步刷新 `INDEX.md`）。
5. **一致性与交付规范**：
   - 注释/文档/README/PR 描述只承诺代码实际保证的行为；行为变化同步更新文档与测试。
   - **不提交未授权的脏文件**（特别警惕 iCloud 同步产生的 `* 2.*` 冲突文件）。
   - 修改涉及已安装的本机 `:45638` 服务时，交付前明确区分「仓库已验证」与「已执行 `uv tool install --force . && otel-agent proxy restart` 并跑通 `harness/smoke.sh`」。

#### `src/otel_agent/AGENTS.md`（后端契约与不变量）
- **行为入口表**（参考 `agentos-api-doc-cli`）：覆盖 Proxy Gateway、Protocol Compat、Auth & Credentials、Telemetry Storage、Session & Analysis、CLI & Daemon、Dashboard Backend 7 组文件与对应单测。
- **必须保持的行为不变量**：
  1. **协议判定**：始终按 `serves_only_responses(provider)` → `api_format == "anthropic"` → Chat 判定，绝不凭模型名称字符串猜测；`Responses Chat Compat` 与 `Codex Grant` 直通互不复用适配逻辑。
  2. **凭据安全与单写者**：OAuth 刷新只写 `~/.otel-agent/auth.json`，不回写 `config.yaml`；`Codex Grant` 刷新令牌一次性轮换，严格单写者；日志/错误摘要/测试禁止出现真实凭证。
  3. **SQLite 并发与性能**：遵循 WAL 模式；只读分析（如 `tool_evaluation`）使用独立只读连接，不建额外任务表、不改写遥测；汇总查询使用覆盖索引，避免扫描大请求/响应正文；禁止重新引入 SSE 轮询。
  4. **守护进程与可观测性**：`proxy` 与 `dashboard` 使用各自 PID 文件；`lifecycle.jsonl` 追加写永不抛错阻塞主流程；后台进程固定 `PYTHONUNBUFFERED=1`。
  5. **测试纪律**：测试验证调用方可观察结果；不要把上游契约 mock 成恒定成功而绕过真实失败路径；不为凑覆盖率堆测试。

#### `frontend/AGENTS.md`（前端契约与不变量）
- **目录入口表**：`src/api/`、`src/pages/`、`src/components/trajectory/`、`src/components/detail/`、`src/styles/tokens.css`、`tests/`。
- **必须保持的行为不变量**：
  1. **原生网关委托**：Debug 页面直接 POST 同源 `/v1/*`，浏览器不接触 provider URL/key，不把上游非 2xx 错误包成伪 200。
  2. **样式与主题**：所有颜色/间距走 `src/styles/tokens.css` 的语义 token，不散落硬编码色值；窄屏（375px）不出现横向溢出。
  3. **测试与检查**：使用 Node 22+ 原生 `--experimental-strip-types --test`（`npm test`）、`oxlint`（`npm run lint`）、`tsc -b`。
  4. **打包同步 landmine**：`hatch_build.py` 优先保留已提交的 `src/otel_agent/dashboard/frontend_dist/`；任何 `frontend/` 改动提交前必须运行 `bash harness/sync-frontend.sh` 并检查 `git status` 无 `* 2.*` 等冲突残留。

---

### 3.2 分级计算型门禁（`harness/`）

#### `harness/checks.sh` 升级规格

支持清晰、可预测的参数模式：
```bash
bash harness/checks.sh                    # L2 默认门禁：pytest + 变更感知前端检查 + frontend_dist/iCloud/docs 检查
bash harness/checks.sh --fast             # L1 快速内循环：按变更文件筛选 pytest + 前端单测/lint
bash harness/checks.sh --all              # L2 全量：强制跑前后端全部检查（CI 默认模式）
bash harness/checks.sh --release          # L3 发布前：--all + uv build + uvx 隔离入口验证 + frontend_dist 校验
bash harness/checks.sh --integration      # L4 追加 integration pytest（需外网/凭据）
bash harness/checks.sh --base origin/main # 指定变更对比基准（兼容分支与 PR）
```

具体检查项与修复点：
1. **准确的变更集合计算**：合并 `git diff --name-only <base>...HEAD`（分支已提交）、`git diff --name-only HEAD`（工作区+暂存区）与 `git ls-files --others --exclude-standard`（未跟踪新文件）。
2. **Python 单测**：统一走 `uv run --locked pytest tests/ -q -m "not integration"`（`--fast` 模式根据改动路径映射到对应 `tests/test_*.py`，无精确映射时回退全量）。
3. **前端验证**（当变更触及 `frontend/` 或 `frontend_dist/`，或 `--all` / `--release`）：
   - `npm test`（补齐目前缺失的前端单测！）
   - `npx tsc -b`（补齐目前缺失的 TypeScript 类型检查！）
   - `npm run lint`（oxlint 零 error）
4. **`frontend_dist` 与 iCloud 冲突门禁**：
   - 改了 `frontend/src/`、`frontend/public/`、`frontend/index.html`、`frontend/package*.json` 时，必须同步更新 `src/otel_agent/dashboard/frontend_dist/`。
   - **始终扫描仓库工作区（特别是 `frontend_dist/`）是否存在 `* [0-9].*` 类 iCloud 冲突副本文件**，发现即 FAIL 并列出文件路径。
   - `--release` 模式下额外校验 `frontend/dist` 与 `src/otel_agent/dashboard/frontend_dist` 文件清单及校验和一致。
5. **知识库一致性检查**：
   - 运行 `uv run --locked python harness/gen_solutions_index.py --check`，验证 `docs/solutions/**/*.md` 的 YAML frontmatter 必填字段（`title` / `module` / `problem_type` / `tags`）及 `docs/solutions/INDEX.md` 是否最新。
6. **打包与入口验收（`--release`）**：
   - `uv build`
   - `uvx --isolated --from . otel-agent --help`（借鉴 `agentos-api-doc-cli`，确认 wheel 打包与 console script 入口可用）

#### 新增辅助脚本
- **`harness/sync-frontend.sh`**：执行 `cd frontend && npm run build`，验证输出含 `index.html`，清空并重新同步到 `src/otel_agent/dashboard/frontend_dist/`，同时扫描清理/提示冲突副本。
- **`harness/smoke.sh`**：用于 `uv tool install --force . && otel-agent proxy restart` 之后的实机验收：
  - 打印 `which otel-agent` 与版本/安装来源
  - 检查 `otel-agent proxy status`
  - 探测 `http://127.0.0.1:${PORT:-45638}/health`
  - 运行 `otel-agent doctor`
- **`harness/gen_solutions_index.py`**：
  - 默认模式：扫描 `docs/solutions/**/*.md`，按分类与模块生成 `docs/solutions/INDEX.md`（含 `module`、`problem_type`、`applies_when`/`tags` 和相对链接）。
  - `--check` 模式：不写文件，发现 frontmatter 缺失或 `INDEX.md` 过期时返回非零退出码并提示修复命令。

#### 新增 CI Workflow：`.github/workflows/ci.yml`
- 触发：`pull_request`、`push` 到 `main`。
- 环境：Ubuntu + `astral-sh/setup-uv` + `actions/setup-node`（Node 22+，带 npm cache）。
- 步骤：`uv sync --locked` → `cd frontend && npm ci` → `bash harness/checks.sh --release --base origin/main`（或在 push main 时 `--release`）。
- 保证本地门禁与 CI 门禁执行**同一份脚本**，零漂移。

---

### 3.3 知识沉淀与文档闭环

1. **`docs/architecture.md`**：
   - 一张 Mermaid 总图展示：`Client → Proxy Gateway (/v1/*) → Router/Converter/Auth Vault → Upstream`、`Proxy → SQLite WAL ← Dashboard API (/api/*) ← React SPA`、`CLI (proxy/dashboard/doctor/update) → PID & lifecycle.jsonl`。
   - 清晰区分两种 Dashboard 运行模式（内嵌于 Proxy vs 独立 `otel-agent dashboard --proxy` 转发）。
   - 标明各层依赖方向与禁止跨边界行为。
2. **`docs/pitfalls.md`**：
   - 沿用 `agentos/docs/pitfalls.md` 的五段结构（适用范围 / 触发条件 / 原因与证据 / 处理或规避 / 相关链接），首期提炼 `otel-agent` 历史上最痛的 7 条高频陷阱：
     1. Dashboard `frontend_dist` 打包 landmine 与安装未重启仍服务旧进程
     2. iCloud Drive 工作区同步产生 `index 2.html` 等冲突副本污染打包产物
     3. Codex Grant 一次性刷新令牌的单写者约束
     4. `config.yaml` 同秒修改导致 mtime 重载跳过
     5. 流式响应格式检测优先级与 JSON chunk 字符串边界切割
     6. SQLite 汇总/列表查询必须走覆盖索引、禁止重新引入 SSE 轮询
     7. `proxy` 与 `dashboard` 独立 PID 文件及 `lifecycle.jsonl` 不得抛错阻塞启动
3. **`docs/solutions/INDEX.md`**：自动生成，成为 Agent 前馈检索唯一入口。
4. **`docs/bugfix/`**：明确用于存放复杂 Bug 复现、根因与验收记录（不影响已有 `docs/plans/` 与 `docs/solutions/`）。

---

### 3.4 项目专属 Skills（可选 Phase 4）

由于项目已通过 `.claude/settings.json` 启用 `compound-engineering`（`ce-plan` / `ce-work` / `ce-debug` / `ce-compound` / `ce-commit`），**不重复搬运 `agentos/skills/ce-*`**，仅按需建立 2 个高度贴合 `otel-agent` 的专属 skill + 移植精简版 `scripts/setup-skills.sh`：
- **`otel-agent-ship-local`**：封装「前端同步 → `checks.sh --release` → 确认 git 状态干净 → `uv tool install --force .` → `otel-agent proxy restart` → `harness/smoke.sh`」闭环。
- **`otel-agent-doc-sync`**：参考 `agentos_studio_frontend` 的 `doc-sync`，在功能交付后对照 diff 校验 `CONCEPTS.md`、`docs/architecture.md`、`docs/pitfalls.md`、`docs/solutions/INDEX.md`、`README.md` 是否需要同步更新。

---

## 4. 分阶段实施与验收步骤（外层 PDCA）

| 阶段 | 改动范围 | 验收标准（通过才进下一阶段） |
| --- | --- | --- |
| **Phase 1：计算型门禁与 CI** | `harness/checks.sh`、`harness/sync-frontend.sh`、`harness/smoke.sh`、`harness/gen_solutions_index.py`、`harness/ENV.md`、`.github/workflows/ci.yml` | 1. `bash harness/checks.sh --fast` 通过<br>2. `bash harness/checks.sh --all` 与 `--release` 在本地全绿（含 pytest、前端 `npm test`/`tsc -b`/`oxlint`、`uv build`、`uvx` 入口校验）<br>3. 故意放置模拟冲突文件可被 iCloud 检查拦截并返回非零码<br>4. `ci.yml` YAML 语法与命令路径核对无误 |
| **Phase 2：分层 `AGENTS.md`** | 根 `AGENTS.md`、`src/otel_agent/AGENTS.md`、`frontend/AGENTS.md` | 1. 清除过时 `SPECKIT` 引用，根文件保持精简路由定位<br>2. 所有引用的文件路径、命令和单测路径在仓库中 100% 真实存在<br>3. 不变量清单与现有代码/`docs/solutions/` 完全一致 |
| **Phase 3：知识地图与快查层** | `docs/architecture.md`、`docs/pitfalls.md`、`docs/solutions/INDEX.md`（脚本生成） | 1. `uv run python harness/gen_solutions_index.py --check` 退出码 0<br>2. 所有 28 篇 `docs/solutions/` 均被索引且链接有效<br>3. `docs/architecture.md` 的模块名、端口、文件路径与代码逐条核实 |
| **Phase 4（可选）：项目 Skills** | `skills/skill-map.md`、`skills/otel-agent-ship-local/`、`skills/otel-agent-doc-sync/`、`scripts/setup-skills.sh` | 1. `./scripts/setup-skills.sh --dry-run` 与 `--status` 正常运行<br>2. 根 `AGENTS.md` 同步登记 Skills 入口 |

---

## 5. 待确认事项

在开始实施前，请确认以下 4 个决策点：

1. **是否包含 Phase 4（项目专属 `skills/` + `scripts/setup-skills.sh`）**？
   - 推荐：包含（只放 2 个 `otel-agent` 专属 skill，不与全局 `ce-*` 冲突），或先只做 Phase 1–3 保持仓库极简。
2. **Python 静态检查（`ruff`）是否纳入 dev 依赖与 `harness/checks.sh`？**
   - 当前环境未安装 `ruff`，`pyproject.toml` 也未声明 `ruff`（但根目录残留 `.ruff_cache`）。推荐暂不强加历史全仓 lint，或仅对新增/改动 Python 文件启用 `ruff check`。
3. **当前工作区里 `frontend_dist/` 下的 7 个 iCloud 冲突副本文件（如 `index 2.html`、`favicon 2.svg`）**：
   - 是否在 Phase 1 一并清理，并在 `harness/checks.sh` 中设为阻断项？
4. **分支策略**：当前在 `fix/openai-gpt5-token-limit` 分支，是否从最新 `main` 新建 `chore/dev-harness` 分支来落地？
