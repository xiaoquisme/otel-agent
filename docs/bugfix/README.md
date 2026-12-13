# Bugfix 诊断与验收记录

本目录用于保存复杂 Bug 的根因分析、复现证据、修复范围与验收结果。命名格式：`YYYY-MM-DD-<slug>.md`。

- 若修复沉淀出可长期复用的架构模式或工程约定，同步整理一篇带 YAML frontmatter 的文档到 `docs/solutions/<category>/` 并运行 `uv run --locked python harness/gen_solutions_index.py`。
- 若属于高频易踩硬坑，同步补充一条摘要到 [docs/pitfalls.md](../pitfalls.md)。

## 推荐结构

```markdown
# <问题标题>

## 现象与复现
- 触发路径、最小复现输入/命令、期望与实际结果。

## 根因与证据
- 完整因果链（含 `file:line`、日志或测试输出；禁止粘贴真实凭据）。

## 修复方案与影响面
- 修改的文件列表、边界处理及同类位置检查。

## 验收记录
- 实际运行的验证命令与结果（区分仓库单测与本机实机冒烟）。
```
