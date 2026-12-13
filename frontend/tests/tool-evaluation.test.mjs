import test from 'node:test'
import assert from 'node:assert/strict'
import { evaluateTools, summarize } from '../src/api/toolEvaluation.ts'

test('manual evaluation handles arbitrary stream boundaries, including UTF-8', async () => {
  const seen = []
  const signal = new AbortController().signal
  const result = await evaluateTools(signal, p => seen.push(p.scanned), (path, opts) => {
    assert.equal(path, '/api/tool-evaluation')
    assert.equal(opts.signal, signal)
    assert.equal(opts.method, 'POST')
    const bytes = new TextEncoder().encode('{"type":"progress","scanned":16}\n{"type":"report","name":"测试"}\n')
    return new Response(new ReadableStream({ start(c) {
      c.enqueue(bytes.slice(0, 8)); c.enqueue(bytes.slice(8, -5)); c.enqueue(bytes.slice(-5)); c.close()
    } }))
  })
  assert.deepEqual(seen, [16])
  assert.equal(result.name, '测试')
})

test('interrupted scans never report success', async () => {
  await assert.rejects(evaluateTools(new AbortController().signal, () => {}, () => new Response('')), /未完成/)
})

test('sort by confirmed failures before suspected and count distinct affected sessions', () => {
  const { tools, totals, affected } = summarize([
    { name: 'a', status: 'suspect', session: 'a' }, { name: 'b', status: 'failed', session: 'b' },
    { name: 'b', status: 'failed', session: 'b' }, { name: 'c', status: 'unknown', session: null },
  ])
  assert.deepEqual(tools.map(t => t.name), ['b', 'a', 'c'])
  assert.equal(affected, 1)
  assert.deepEqual(totals, { failed: 2, suspect: 1, unknown: 1, success: 0 })
})
