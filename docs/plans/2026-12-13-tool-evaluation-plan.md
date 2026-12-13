# Sessions 工具失败评估

按已确认原型，仅手动触发，不执行工具或模型。

1. 读取 UTC [T−24h,T) 的 SQLite 记录，按时间、ID 排序，独立只读连接。支持 Chat、Messages、Responses 和 StreamCapture 快照。以会话和调用 ID 去重，无法确认的历史错误单列。测试时序、冲突、隐私、空数据和损坏记录。
2. POST /api/tool-evaluation 以 NDJSON 返回进度和最终报告。独立 Dashboard 指定代理时转发。断开即停止迭代，不建任务表或改写遥测。
3. Sessions 手动扫描、取消、重试，双栏汇总及明细、证据跳转。构建前端，同步已跟踪的发布资源，运行前端测试和 harness。仅提交本次改动，按 AGENTS.md 更新本机 CLI。
