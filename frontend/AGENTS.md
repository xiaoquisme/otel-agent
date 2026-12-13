# 前端开发指南 (`frontend/`)

本文件定义 Dashboard React + TypeScript + Vite 前端的目录入口、行为不变量与打包发布契约。仓库级工作流见根 [AGENTS.md](../AGENTS.md)，系统总览见 [docs/architecture.md](../docs/architecture.md)。

## 一、目录入口与验收重点

| 要改的行为 | 实现入口 | 验收重点 |
| --- | --- | --- |
| 路由与全局布局 | `src/router.tsx`, `src/layouts/DashboardLayout.tsx`, `src/components/Header.tsx` | 深链刷新（`/request/:id`、`/sessions/:id`）正常，导航状态与快捷键不冲突 |
| API 客户端与类型契约 | `src/api/client.ts`, `src/api/debug.ts`, `src/api/toolEvaluation.ts`, `src/api/types.ts` | 与后端 `src/otel_agent/dashboard/api.py` / `routes.py` 字段一致；流式 NDJSON 正确处理分块边界与中止 |
| 请求列表与详情（Trajectory / 拆分拖动 / 下载） | `src/pages/ListPage.tsx`, `src/pages/DetailPage.tsx`, `src/components/trajectory/`, `src/components/detail/`, `src/components/ExportButtons.tsx` | 分栏拖动边界（`src/components/trajectory/*.test.ts`）、请求 JSON 下载直接复用已加载详情不二次拉取 |
| 会话列表、会话轨迹与工具失败评估 | `src/pages/SessionsPage.tsx`, `src/pages/SessionPage.tsx`, `src/pages/ToolEvaluation.tsx`, `src/lib/session.ts` | 覆盖 `tests/tool-evaluation.test.mjs`：手动扫描、取消、重试、证据跳转、空态与中断不报成功 |
| 用量统计与延迟图表 | `src/pages/UsagePage.tsx`, `src/components/UsageOverview.tsx`, `src/components/UsageChart.tsx`, `src/components/LatencyChart.tsx`, `src/hooks/useUsage.ts` | 守卫非字符串 URL、空数据集不报错、时间周期切换重置 loading |
| 原生网关调试页（Debug） | `src/pages/DebugPage.tsx`, `src/pages/DebugPage.css`, `src/api/debug.ts` | 覆盖 `tests/debug.test.mjs` 与 `tests/debug-page.test.mjs`：端点白名单、原生 `/v1/*` 委托、错误状态不伪装 200 |
| 主题与响应式样式 | `src/styles/tokens.css`, `src/styles/globals.css`, `src/styles/responsive.css` | 统一使用 `tokens.css` 语义变量；375px 窄屏无横向溢出 |

## 二、需要保持的行为（不变量）

1. **Debug 原生网关委托**：浏览器仅向同源白名单 `/v1/*`（`/v1/chat/completions`、`/v1/messages`、`/v1/responses`）发送固定单轮请求体，不接触任何 provider URL、API Key 或自定义任意 URL；HTTP 200 内含错误字段或 Responses `incomplete`/`failed`/`cancelled` 均不得标记为成功。
2. **无 SSE 轮询**：前端采用按需拉取 / 手动刷新或显式触发流（如 Tool Evaluation 的 NDJSON），不得恢复后台长连 SSE 轮询。
3. **语义化样式令牌**：新增颜色、边框、表面层级优先使用 `src/styles/tokens.css` 的既有 token（见 [light-theme-token-roles.md](../docs/solutions/design-patterns/light-theme-token-roles.md)），不散落硬编码色值。
4. **安全渲染**：上游模型返回的文本或 HTML 片段按纯文本/受控 Markdown 渲染，防止脚本注入。
5. **打包同步契约（Landmine）**：
   - `frontend/dist/` 被 `.gitignore` 忽略，真正打入 Python wheel 的是已跟踪的 `src/otel_agent/dashboard/frontend_dist/`。
   - 修改 `frontend/` 源码后，提交前**必须**执行 `bash harness/sync-frontend.sh` 同步 `frontend_dist/`，并确认没有 `* 2.*` 等同步冲突副本。

## 三、验证与构建命令

依赖锁定在 `frontend/package-lock.json`（安装用 `npm ci`），运行环境要求 **Node.js >= 22**。

```bash
cd frontend
npm test          # Node 内置测试运行器（tests/*.test.mjs 与 src/components/trajectory/*.test.ts）
npm run lint      # oxlint（门禁要求零 error）
npx tsc -b        # TypeScript 类型检查
```

同步打包产物与全量门禁（在仓库根目录执行）：

```bash
bash harness/sync-frontend.sh
bash harness/checks.sh --release
```
