---
name: otel-agent-doc-sync
description: Audit and synchronize otel-agent documentation (CONCEPTS.md, docs/architecture.md, docs/pitfalls.md, docs/solutions/INDEX.md, AGENTS.md, README.md) against the current git diff before finishing a task or opening a PR.
---

# otel-agent Doc Sync

在任务收尾、里程碑或提 PR 前，对照实际代码变更检查文档是否漂移，保持「说明与实现一致」。

## 1. 盘点本次变更面

```bash
git status --short
git diff --stat origin/main...HEAD
git diff --stat
```

## 2. 逐项核对文档同步清单

| 若本次改动涉及 | 必查并按需更新的文档 |
| --- | --- |
| 新增或变更核心领域概念、状态语义或专有机制 | [CONCEPTS.md](../../CONCEPTS.md) |
| 新增/删除模块、修改服务端口、运行态文件或 Proxy/Dashboard 边界 | [docs/architecture.md](../../docs/architecture.md)、对应子目录 `AGENTS.md` |
| 新增/修改 CLI 命令、参数、配置项或 HTTP API 入口 | [README.md](../../README.md)、[src/otel_agent/AGENTS.md](../../src/otel_agent/AGENTS.md) |
| 修改前端页面路由、API 契约、样式令牌或测试入口 | [frontend/AGENTS.md](../../frontend/AGENTS.md) |
| 排除了值得复用的高频坑 | [docs/pitfalls.md](../../docs/pitfalls.md)（先查重，禁止写敏感信息） |
| 沉淀了新架构模式/约定/排障方案到 `docs/solutions/` | 补齐 YAML frontmatter（`module`、`problem_type`、`tags`），并运行 `uv run --locked python harness/gen_solutions_index.py` |
| 修改环境依赖、门禁命令或本机升级流程 | [harness/ENV.md](../../harness/ENV.md) |
| 新增/调整项目专属 skill | [skills/skill-map.md](../skill-map.md) |

## 3. 确定性校验

1. 刷新并校验解决方案索引：
   ```bash
   uv run --locked python harness/gen_solutions_index.py --check
   ```
2. 抽查新增或改动的 Markdown 相对链接，确认指向的源码、测试和文档路径真实存在。
3. 运行 `bash harness/checks.sh --fast`（或完整 `bash harness/checks.sh`）确认门禁全绿。

## 原则

- 只承诺代码实际保证的行为；不编造未实现的开关或回退机制。
- 已有权威文档覆盖的内容直接链接，不复制多份平行说明。
