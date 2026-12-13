from unittest.mock import patch

import httpx
import pytest
from fastapi.testclient import TestClient

from otel_agent.config import Config, Provider
from otel_agent.logger import TelemetryLogger
from otel_agent.openai_params import apply_chat_param_compat
from otel_agent.server import create_app


@pytest.mark.parametrize('model', ['gpt-5', 'gpt-5-mini', 'gpt-5.1-2025-11-13', 'gpt-5.4-mini'])
def test_explicit_limit_wins_without_mutating_client_body(model):
    provider = Provider('alias', 'https://api.openai.com/v1', 'test')
    body = {'model': model, 'max_tokens': 16, 'max_completion_tokens': 99}
    assert apply_chat_param_compat(provider, body) == {'model': model, 'max_completion_tokens': 99}
    assert body['max_tokens'] == 16


@pytest.mark.parametrize('host, model, dialect', [
    ('api.openai.com.example.org', 'gpt-5.1', 'openai'),
    ('relay.example.org', 'gpt-5.1', 'openai'),
    ('api.openai.com', 'gpt-5.1', 'anthropic'),
    ('api.openai.com', 'gpt-50', 'openai'),
    ('api.openai.com', 'gpt-4o', 'openai'),
    ('api.openai.com', 'o3-mini', 'openai'),
])
def test_other_upstreams_and_families_keep_legacy_limit(host, model, dialect):
    provider = Provider('openai', f'https://{host}/v1', 'test', api_format=dialect)
    body = {'model': model, 'max_tokens': 16}
    assert apply_chat_param_compat(provider, body) == {'model': model, 'max_tokens': 16}


@pytest.mark.parametrize('route', ['chat/completions', 'messages', 'responses'])
@pytest.mark.parametrize('stream', [False, True])
def test_upstream_chat_limit_after_translation(tmp_path, route, stream):
    path = tmp_path / 'config.yaml'
    path.write_text('providers:\n- name: alias\n  base_url: https://api.openai.com/v1\n  api_key: test\n')
    telemetry = TelemetryLogger(tmp_path / 'test.sqlite')
    payload = ({'input': 'hi', 'max_output_tokens': 16} if route == 'responses' else
               {'messages': [{'role': 'user', 'content': 'hi'}], 'max_tokens': 16})
    try:
        with TestClient(create_app(Config(path), telemetry)) as client:
            method = 'stream' if stream else 'post'
            with patch(f'httpx.AsyncClient.{method}') as send:
                response = httpx.Response(200, json={'choices': [{'message': {'role': 'assistant', 'content': 'ok'}, 'finish_reason': 'stop'}]})
                if stream:
                    send.return_value.__aenter__.return_value = httpx.Response(200, text='data: [DONE]\n\n')
                else:
                    send.return_value = response
                result = client.post('/v1/' + route, json=dict(payload, model='alias/gpt-5.1', stream=stream))
                assert result.status_code == 200
                sent = send.call_args.kwargs['json']
                assert sent['max_completion_tokens'] == 16
                assert 'max_tokens' not in sent
    finally:
        telemetry.close()
