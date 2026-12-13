"""Read-only assessment of tool calls observed by the gateway, never replayed."""

import json
import re
import sqlite3
from contextlib import closing
from datetime import datetime, timedelta, timezone
from pathlib import Path


def _items(value):
    if isinstance(value, list):
        yield from (item for item in value if isinstance(item, dict))


def _object(text):
    if isinstance(text, str) and text.lstrip().startswith('{'):
        try:
            return json.loads(text)
        except (ValueError, RecursionError):
            pass
    return None


def _calls(body):
    if body.get('streamed'):
        for call in _items(body.get('tool_calls')):
            yield call.get('id'), call.get('name')
    for choice in _items(body.get('choices')):
        message = choice.get('message')
        if isinstance(message, dict):
            for call in _items(message.get('tool_calls')):
                fn = call.get('function')
                if isinstance(fn, dict):
                    yield call.get('id'), fn.get('name')
    for block in _items(body.get('content')):
        if block.get('type') == 'tool_use':
            yield block.get('id'), block.get('name')
    for item in _items(body.get('output')):
        if item.get('type') == 'function_call':
            yield item.get('call_id'), item.get('name')


def _results(body):
    for msg in _items(body.get('messages')):
        if msg.get('role') == 'tool':
            yield msg.get('tool_call_id'), msg.get('content'), None
        elif msg.get('role') == 'user':
            for block in _items(msg.get('content')):
                if block.get('type') == 'tool_result':
                    yield block.get('tool_use_id'), block.get('content'), block.get('is_error')
    for item in _items(body.get('input')):
        if item.get('type') == 'function_call_output':
            yield item.get('call_id'), item.get('output'), None


# Only emit fixed labels. Tool output can contain credentials, code and user data.
_HINTS = [
    (r'^(?:error: *)?(?:enoent|no such file|file not found)', '文件不存在'),
    (r'^(?:error: *)?(?:eacces|permission denied|access denied)', '权限不足'),
    (r'^(?:error: *)?(?:timeout|timed out|command timed out)', '超时'),
    (r'^traceback \(most recent call last\)', 'Python 异常'),
    (r'(?:^|\n)command exited with code -?[1-9]\d*\s*$', '非零退出码'),
    (r'^(?:error:|failed:|could not find the exact text)', '错误文本'),
]


def classify(output, is_error, tool=None):
    if isinstance(output, list):
        output = '\n'.join(b['text'] for b in _items(output) if isinstance(b.get('text'), str))
    text = output.strip() if isinstance(output, str) else ''
    if isinstance(is_error, bool):
        if not is_error:
            return 'success', 'is_error=false'
        status, rule = 'failed', 'is_error=true'
    else:
        obj = output if isinstance(output, dict) else _object(text) or {}
        # A file or search hit can itself be JSON with a status/error field.
        if tool and tool.lower() in ('read', 'read_file', 'grep', 'search', 'webfetch'):
            obj = {}
        flags = []
        for key in ('isError', 'is_error', 'success'):
            if isinstance(obj.get(key), bool):
                failed = obj[key] if key != 'success' else not obj[key]
                flags.append(('failed' if failed else 'success', f'{key}={str(obj[key]).lower()}'))
        if obj.get('status') in ('failed', 'error', 'success'):
            flags.append(('success' if obj['status'] == 'success' else 'failed', 'status=' + obj['status']))
        if len({flag[0] for flag in flags}) > 1:
            return 'unknown', '结构化状态冲突'
        if flags:
            return flags[0]
        if obj.get('error'):
            return 'suspect', '结果含 error 字段'
        status, rule = 'unknown', '结果无明确状态'
    for pattern, label in _HINTS:
        if re.search(pattern, text, re.I):
            return ('failed', f'{rule} · {label}') if is_error else ('suspect', label)
    return status, rule


def _key(session, call_id):
    if session and isinstance(call_id, str) and call_id.strip():
        return session, call_id
    return None


def scan(path: Path, end: datetime | None = None):
    end = end or datetime.now(timezone.utc)
    bounds = ((end - timedelta(hours=24)).isoformat(), end.isoformat())
    window = {'start': bounds[0], 'end': bounds[1]}
    calls = []
    pending = {}
    unmatched = {}
    incomplete = 0
    with closing(sqlite3.connect(path.resolve().as_uri() + '?mode=ro', uri=True,
                                 check_same_thread=False)) as db:
        db.row_factory = sqlite3.Row
        db.execute('BEGIN')
        where = ' FROM requests WHERE timestamp >= ? AND timestamp < ?'
        total = db.execute('SELECT count(*)' + where, bounds).fetchone()[0]
        window['total'] = total
        yield dict(window, type='progress', scanned=0)
        rows = db.execute('SELECT id,timestamp,session_id,model_name,request_body,response_body'
                          + where + ' ORDER BY timestamp,id', bounds)
        for n, row in enumerate(rows, 1):
            # Bound retained metadata and fail closed, never return a partial report.
            if len(calls) + len(unmatched) > 100_000:
                yield {'type': 'error', 'reason': 'limit'}
                return
            session = row['session_id']
            req, resp = _object(row['request_body']), _object(row['response_body'])
            if (req is None or resp is None or resp.get('content_truncated')
                    or '[otel-agent elided ' in row['request_body']
                    or '[otel-agent elided ' in row['response_body']):
                incomplete += 1
            # Inputs precede outputs even when both are recorded on one request.
            for cid, output, flag in _results(req or {}):
                key = _key(session, cid)
                call = pending.get(key)
                status, rule = classify(output, flag, call['name'] if call else None)
                if call is None:
                    if status in ('failed', 'suspect'):
                        unmatched.setdefault(key or (None, row['id']),
                                             {'result_id': row['id'], 'rule': rule, 'status': status})
                elif call['result_id'] is None:
                    call.update(result_id=row['id'], status=status, rule=rule)
                elif call['status'] != status:
                    call.update(status='unknown', rule='回传状态冲突')
            for cid, name in _calls(resp or {}):
                key = _key(session, cid)
                call = dict(id=row['id'], session=session, time=row['timestamp'],
                            model=row['model_name'] or '—', name=name if isinstance(name, str) and name else '—',
                            status='unknown', rule='缺少回传' if key else '缺少会话或调用 ID', result_id=None)
                calls.append(call)
                if key is not None:
                    if key in pending:
                        if pending[key] is not None:
                            pending[key].update(status='unknown', rule='调用 ID 冲突', result_id=None)
                        call['rule'] = '调用 ID 冲突'
                        pending[key] = None
                    else:
                        pending[key] = call
            if n % 16 == 0:
                yield dict(window, type='progress', scanned=n)
    yield dict(window, type='report', scanned=total, calls=calls, incomplete=incomplete,
               unmatched=list(unmatched.values()))
