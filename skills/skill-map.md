# Skills 使用地图

本表索引 `otel-agent` 仓库专属 skill。通用工程工作流（`ce-plan`、`ce-work`、`ce-debug`、`ce-simplify-code`、`ce-compound`、`ce-commit` 等）由全局 `compound-engineering` 插件提供，不在此重复维护。

实际执行前先阅读对应 `SKILL.md`，并遵守根 [AGENTS.md](../AGENTS.md) 与子目录 `AGENTS.md`。新增、删除或调整 skill 时同步更新本表，并重新运行 `./scripts/setup-skills.sh`。

| Skill | 能做什么 | 什么时候调用 |
| --- | --- | --- |
| [otel-agent-ship-local](otel-agent-ship-local/SKILL.md) | 串联前端产物同步、`harness/checks.sh --release`、`uv tool install --force .`、`otel-agent proxy restart` 与 `harness/smoke.sh` 实机验收。 | 需要把当前仓库改动真正发布到本机 `:45638` 常驻代理，或修改了 Dashboard 前端/CLI 后做本机生效验证。 |
| [otel-agent-doc-sync](otel-agent-doc-sync/SKILL.md) | 对照 `git diff` 校对 `CONCEPTS.md`、`docs/architecture.md`、`docs/pitfalls.md`、`docs/solutions/INDEX.md`、`AGENTS.md` 与 `README.md` 是否存在漂移。 | 功能或架构改动收尾、准备发 PR 或合并前，确保文档与实现保持一致。 |
