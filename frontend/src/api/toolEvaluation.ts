export type Progress = { start: string; end: string; total: number; scanned: number }
export type Status = 'failed' | 'suspect' | 'unknown' | 'success'
export type ToolCall = {
  id: number; time: string; name: string; model: string; session: string | null
  status: Status; rule: string; result_id: number | null
}
export type Report = Progress & {
  calls: ToolCall[]; incomplete: number
  unmatched: { result_id: number; status: Status; rule: string }[]
}

export async function evaluateTools(signal: AbortSignal, progress: (p: Progress) => void, request = fetch): Promise<Report> {
  const response = await request('/api/tool-evaluation', { method: 'POST', signal })
  if (!response.ok || !response.body) throw new Error(`评估请求失败 (${response.status})`)
  const reader = response.body.pipeThrough(new TextDecoderStream()).getReader()
  let buffer = ''
  try {
    while (true) {
      const { done, value } = await reader.read()
      if (done) throw new Error('评估未完成，连接已断开')
      buffer += value
      let end: number
      while ((end = buffer.indexOf('\n')) >= 0) {
        const event = JSON.parse(buffer.slice(0, end))
        buffer = buffer.slice(end + 1)
        if (event.type === 'report') return event
        if (event.reason === 'limit') throw new Error('调用数量超过安全上限，评估未完成')
        if (event.type !== 'progress') throw new Error('无法读取遥测记录，请检查代理和数据库')
        progress(event)
      }
    }
  } finally {
    await reader.cancel().catch(() => {})
  }
}

export const labels = { failed: '明确失败', suspect: '疑似失败', unknown: '未知', success: '明确成功' }
export const statuses = Object.keys(labels) as Status[]

export function summarize(calls: ToolCall[]) {
  const counts = () => ({ failed: 0, suspect: 0, unknown: 0, success: 0 })
  const totals = counts()
  const groups = new Map<string, { name: string; rows: ToolCall[]; counts: typeof totals }>()
  const affected = new Set<string>()
  for (const call of calls) {
    const group = groups.get(call.name) ?? { name: call.name, rows: [] as ToolCall[], counts: counts() }
    group.rows.push(call)
    group.counts[call.status]++
    totals[call.status]++
    if (call.status === 'failed' && call.session) affected.add(call.session)
    groups.set(call.name, group)
  }
  const tools = [...groups.values()].sort((a, b) => b.counts.failed - a.counts.failed || b.counts.suspect - a.counts.suspect)
  return { totals, tools, affected: affected.size }
}
