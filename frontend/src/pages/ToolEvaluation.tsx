import { useEffect, useMemo, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import { evaluateTools, labels, statuses, summarize, type Progress, type Report, type Status } from '../api/toolEvaluation'
import { isInferredSession, sessionPath } from '../lib/session'
import './ToolEvaluation.css'

const local = (iso: string) => new Date(iso).toLocaleString('zh-CN', { hour12: false })
const pageSize = 5

export default function ToolEvaluation() {
  const active = useRef<AbortController | null>(null)
  const [report, setReport] = useState<Report>()
  const [progress, setProgress] = useState<Progress>()
  const [notice, setNotice] = useState('')
  const [visible, setVisible] = useState(false)
  useEffect(() => () => active.current?.abort(), [])

  async function start() {
    if (active.current) return
    const controller = new AbortController()
    active.current = controller
    setNotice('')
    setVisible(true)
    setProgress({ start: '', end: '', total: 0, scanned: 0 })
    try {
      const next = await evaluateTools(controller.signal, setProgress)
      if (!controller.signal.aborted) setReport(next)
    } catch (e) {
      setNotice(controller.signal.aborted ? '已取消，本次评估未完成' : e instanceof Error ? e.message : '评估未完成')
    } finally {
      active.current = null
      setProgress(undefined)
    }
  }

  return <section className="te" aria-label="工具失败评估">
    <div className="te-line">
      <strong>工具失败评估</strong><span>最近 24 小时 · 仅分析本地记录，不重新执行工具</span>
      {report && !progress && <button className="te-push" onClick={() => { setNotice(''); setVisible(!visible || !!notice) }}>
        {notice || !visible ? '查看上次报告' : '收起报告'}</button>}
      {progress ? <button className="te-push" onClick={() => active.current?.abort()}>取消扫描</button> :
        <button className="te-primary te-push" onClick={start}>{report ? '重新评估' : '评估工具失败'} · 24h</button>}
    </div>
    {progress && <div role="status" className="te-line">
      <progress max={progress.total || 1} value={progress.total ? progress.scanned : undefined} />
      {progress.start ? `已扫描 ${progress.scanned} / ${progress.total} 条请求` : '正在读取请求…'}
    </div>}
    {visible && notice && <p role="alert">{notice}</p>}
    {visible && report && !progress && !notice && <Results report={report} />}
  </section>
}

function Results({ report }: { report: Report }) {
  const { tools, totals, affected } = useMemo(() => summarize(report.calls), [report])
  const [index, setIndex] = useState(0)
  const tool = tools[index]
  const [tab, setTab] = useState<Status>()
  const status = tab ?? statuses.find(s => tool?.counts[s]) ?? 'failed'
  const [model, setModel] = useState('')
  const [rule, setRule] = useState('')
  const [page, setPage] = useState(0)
  const rows = tool?.rows.filter(c => c.status === status).reverse() ?? []
  const filtered = rows.filter(c => (!model || c.model === model) && (!rule || c.rule === rule))
  const count = report.calls.length
  const known = totals.success + totals.failed
  const offset = page * pageSize
  function select(i: number, s?: Status) {
    setIndex(i); setTab(s); setModel(''); setRule(''); setPage(0)
  }
  return <>
    <div className="te-line" role="status">{local(report.start)} — {local(report.end)} · 已扫描 {report.total} 条请求
      {report.incomplete > 0 && <span className="suspect">{report.incomplete} 条正文缺失、截断或无法解析，结果可能不完整</span>}
    </div>
    {!count ? <p>{report.total ? '未识别到工具调用' : '此时间段没有请求'}</p> : <>
      <div className="te-stats"><div>工具调用<b>{count}</b></div>
        {statuses.map(s => <div key={s}>{labels[s]}<b className={s}>{totals[s]}</b></div>)}
      </div>
      <div className="te-line">可判定覆盖率 {(100 * known / count).toFixed(1)}% · {known ? totals.failed ? `明确失败涉及 ${tools.filter(t => t.counts.failed).length} 个工具、${affected} 个会话` : '未发现明确失败' : '无可明确判定的结果'} · 疑似和未知不计入明确失败</div>
      <div className="te-split">
        <div className="te-panel"><h3>按工具汇总</h3><div className="te-scroll"><table>
          <thead><tr><th>工具</th><th>调用</th><th>失败 ↓</th><th>疑似</th><th>未知</th><th>成功</th><th>最近失败</th></tr></thead>
          <tbody>{tools.map((t, i) => {
            const last = t.rows.findLast(c => c.status === 'failed')
            return <tr key={t.name} className={i === index ? 'chosen' : ''}>
              <td><button aria-pressed={i === index} onClick={() => select(i)}>{t.name}</button></td><td>{t.rows.length}</td>
              {statuses.map(s => <td className={t.counts[s] ? s : ''} key={s}>{t.counts[s]}</td>)}
              <td title={last && local(last.time)}>{last ? new Date(last.time).toLocaleTimeString() : '—'}</td>
            </tr>
          })}</tbody>
        </table></div></div>
        <div className="te-panel"><h3>{tool.name} · 调用明细</h3>
          <div className="te-line">{statuses.map(s => <button key={s} aria-pressed={status === s} onClick={() => select(index, s)}>{labels[s]} {tool.counts[s]}</button>)}</div>
          <div className="te-line">{(['model', 'rule'] as const).map(field => <select key={field} aria-label={field === 'model' ? '模型' : '判定依据'} value={field === 'model' ? model : rule} onChange={e => { setPage(0); (field === 'model' ? setModel : setRule)(e.target.value) }}>
            <option value="">{field === 'model' ? '全部模型' : '全部判定依据'}</option>
            {[...new Set(rows.map(c => c[field]))].map(v => <option key={v}>{v}</option>)}
          </select>)}</div>
          {!filtered.length && <p>没有匹配的调用</p>}
          {filtered.slice(offset, offset + pageSize).map((c, i) => <details key={`${index}-${status}-${c.id}-${offset+i}`} open={i === 0}>
            <summary>{local(c.time)}　<strong>{c.rule}</strong>　{c.model}</summary>
            <div className="te-line"><span className={status}>{labels[status]}</span>
              <Link target="_blank" to={`/request/${c.id}`}>查看调用 #{c.id}</Link>
              {c.result_id != null && <Link target="_blank" to={`/request/${c.result_id}`}>查看结果 #{c.result_id}</Link>}
              {c.session ? <Link target="_blank" to={sessionPath(c.session)}>会话轨迹{isInferredSession(c.session) && '（推断）'}</Link> : '无会话 ID'}
            </div>
          </details>)}
          {filtered.length > pageSize && <div className="te-line">{offset + 1}–{Math.min(filtered.length, offset + pageSize)} / {filtered.length}
            <button disabled={!page} onClick={() => setPage(page - 1)}>上一页</button><button disabled={offset + pageSize >= filtered.length} onClick={() => setPage(page + 1)}>下一页</button></div>}
        </div>
      </div>
    </>}
    {!!report.unmatched.length && <details><summary>未关联线索 ({report.unmatched.length}) · 无法确认发起时间或调用身份，不计入汇总</summary>
      {report.unmatched.map((u, i) => <div className="te-line" key={i}>{labels[u.status]} · {u.rule}<Link target="_blank" to={`/request/${u.result_id}`}>查看结果 #{u.result_id}</Link></div>)}
    </details>}
  </>
}
