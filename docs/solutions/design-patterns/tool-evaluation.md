---
module: dashboard
tags: [sessions, tools, telemetry, streaming]
problem_type: design_pattern
---

# Count tool outcomes from paired telemetry, not HTTP status

A model response originates a tool call. The tool result usually arrives on a later request, often repeated throughout the conversation. Use the response row's timestamp to bound the scan, pair by session and call ID, process inputs before outputs on each row, and retain the first result link. Do not infer the origin from a historical assistant message. StreamCapture snapshots use top-level tool_calls with id and name across protocols. Keep unpaired error evidence outside totals.

Run only on manual POST, separate from session rollups. Use a dedicated read-only SQLite snapshot, stream progress, and treat a missing terminal report as incomplete. Return fixed rule labels rather than excerpts of tool output. A text-only result without evidence is unknown, not a success; nonzero shell exits alone are only suspicious.
