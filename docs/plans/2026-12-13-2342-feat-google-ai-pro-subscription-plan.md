---
title: "feat: 通过 otel-agent 使用 Google AI Pro 订阅进行裸模型推理"
type: feat
status: deferred
date: 2026-12-13
---

# Google AI Pro 订阅接入（暂缓）

**当前决定：只保留调研，不实施。** 只有 Google 明确允许外部客户端使用订阅额度直接推理、提供受支持的接口，且用户确认恢复时，才进入开发。找不到授权或无法确认计费来源时继续搁置。

## 目标与边界

通用 OpenAI 客户端通过 otel-agent 的 `POST /v1/chat/completions` 调用模型，使用已有 Google AI Pro 订阅额度，不额外产生 API 费用。首期只做文本对话和 SSE 流式输出。客户端控制消息历史和系统提示；代理不注入 Agent 身份、工作区上下文或内置工具，不执行 Agent 循环。

不将 Gemini Developer API、开发者抵扣金或 `agy` 包装当作达标方案。未来若接受独立计费或 Agent 模式，另开计划，不做静默降级。

## 调研记录（2026-12-13）

- 本机 `agy 1.5.30` 可查询额度，非交互 JSON 请求成功。空目录中仅要求回复 `OK`，单次报告 18,599 个输入 token；不能据此推算订阅扣费。`agy models` 超时，未确认可用模型列表。[Headless](https://antigravity.google/docs/cli/headless/) 和 [ACP](https://antigravity.google/docs/cli/acp/) 均为 Agent 接口。
- [Antigravity 条款](https://antigravity.google/terms) 限制在官方运行时外使用订阅权益及将其作为外部 Agent 的裸模型代理，可能导致 Antigravity 访问暂停。已有 CLI 登录态不等于具备外部 API 授权。
- [CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI) 与 [Antigravity Tools](https://github.com/lbjlaq/Antigravity-Manager) 有 OpenAI 协议转换实现；后者可能改写提示。[opencode-antigravity-auth](https://github.com/NoeFabris/opencode-antigravity-auth) 是插件而非独立服务。仅查阅公开资料，未用账号实测，不引入这些依赖。

## 恢复后的执行顺序

1. **复核授权和计费。** 记录届时官方条款、接口文档、授权方式、套餐与地区适用性、超额行为及核验日期。必须能确认额度耗尽后拒绝请求而非自动扣费。不套用 `CONCEPTS.md` 中 Codex Grant 的授权假设，不导入桌面端凭据。
2. **验证最小请求。** 获用户同意后以官方接口发送一条短文本，对照官方用量或账单记录确认额度来源。检查实际出站消息及响应，确认没有额外 Agent 上下文或工具执行。无法验证则停止，不接入默认路由。
3. **接入现有网关。** 先检查 `src/otel_agent/server.py` 的 Chat Completions 路由能否直接复用，再决定是否需要适配器。仅显式配置生效；保留现有 Provider、默认模型和路由。记录上游实际返回的 usage，缺失时标为未知，日志不含授权信息。
4. **验收与回退。** 用模拟上游覆盖普通响应、SSE 结束与取消、401/403、额度耗尽、超时及禁止回退到付费模型。验证其他 Provider 不受影响，运行 `bash harness/checks.sh`。移除新增配置并重载后，应恢复原路由且不再发出 Google 请求。

首期不做 `/v1/responses`、工具调用、多账号轮换或 Dashboard 改版。若后续扩展 Responses，参考 [现有兼容层约定](../solutions/architecture-patterns/responses-chat-compat.md)。
