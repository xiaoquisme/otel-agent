import json
from datetime import datetime, timedelta, timezone

from fastapi import FastAPI
from fastapi.testclient import TestClient

from otel_agent.dashboard.api import DashboardAPI
from otel_agent.dashboard.routes import router, set_api
from otel_agent.storage.sqlite import SQLiteStorage
from otel_agent.tool_evaluation import classify, scan


def test_tool_evidence():
    assert classify('Error: example', False)[0] == 'success'
    assert classify('{"status":"failed"}', None, 'Read')[0] == 'unknown'
    assert classify({'isError': True, 'success': True}, None)[0] == 'unknown'
    assert classify('logged error in application', None)[0] == 'unknown'
    assert classify([{'text': 'Permission denied'}], None)[0] == 'suspect'


def test_parallel_calls_conflicts_and_missing_body(tmp_path):
    db = tmp_path / 'events.sqlite'
    storage = SQLiteStorage(db)
    storage.initialize()
    assert list(scan(db))[-1]['calls'] == []
    calls = {'output': [{'type': 'function_call', 'name': 'tool', 'call_id': k} for k in 'abc']}
    results = {'input': [{'type': 'function_call_output', 'call_id': k,
                          'output': {'isError': k == 'b'}} for k in 'cba']}
    for req, resp in [('broken', calls), (json.dumps(results), {}),
                      (json.dumps({'input': [{'type': 'function_call_output', 'call_id': 'c',
                                             'output': {'isError': True}}]}), {})]:
        storage.log_request(method='POST', url='/v1/responses', request_headers={},
                            request_body=req, response_headers={}, response_status=200,
                            response_body=json.dumps(resp), latency_ms=1, session_id='run')
    storage.close()
    report = list(scan(db))[-1]
    assert report['incomplete'] == 1
    assert [c['status'] for c in report['calls']] == ['success', 'failed', 'unknown']


def test_scan(tmp_path):
    db = tmp_path / 'test.sqlite'
    storage = SQLiteStorage(db)
    storage.initialize()
    end = datetime.now(timezone.utc)

    def log(req, resp, session='s', age=1):
        storage.log_request(method='POST', url='/v1/messages', request_headers={},
                            request_body=json.dumps(req), response_headers={},
                            response_status=200, response_body=json.dumps(resp), latency_ms=1,
                            session_id=session, timestamp=(end - timedelta(hours=age)).isoformat())

    call = {'content': [{'type': 'tool_use', 'name': 'Read', 'id': 'a'}]}
    result = {'messages': [{'role': 'user', 'content': [
        {'type': 'tool_result', 'tool_use_id': 'a', 'is_error': True, 'content': 'ENOENT secret'},
        {'type': 'tool_result', 'tool_use_id': 'old', 'is_error': True}]}]}
    log(call, {'content': [{'type': 'tool_use', 'id': 'old', 'name': 'Old'}]}, age=25)
    log({}, call, age=24)
    log(result, {'streamed': True, 'tool_calls': [{'name': 'bash', 'id': 'b'}]})
    log(result, {})
    log({'input': [{'type': 'function_call_output', 'call_id': 'b', 'output': 'Command exited with code 1'}]}, {})
    log({}, {'choices': [{'message': {'tool_calls': [{'id': 'a', 'function': {'name': 'Retry'}}]}}]}, 'other')
    log({'messages': [{'role': 'tool', 'tool_call_id': 'a', 'content': '{"success":true}'}]}, {}, 'other')
    log({}, {'output': [{'type': 'function_call', 'name': 'Edit', 'call_id': 'c'}]})
    log({}, call, age=0)
    storage.close()
    events = list(scan(db, end))
    report = events[-1]
    assert report['total'] == 7
    assert [(x['name'], x['status']) for x in report['calls']] == [
        ('Read', 'failed'), ('bash', 'suspect'), ('Retry', 'success'), ('Edit', 'unknown')]
    assert report['calls'][0]['result_id'] == 3
    assert len(report['unmatched']) == 1
    assert 'secret' not in json.dumps(events)

    app = FastAPI()
    app.include_router(router)
    set_api(DashboardAPI(db))
    with TestClient(app) as client:
        response = client.post('/api/tool-evaluation')
        assert response.status_code == 200
        assert json.loads(response.text.splitlines()[-1])['type'] == 'report'
