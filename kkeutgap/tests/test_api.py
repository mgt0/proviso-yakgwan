"""가짜 AI로 여섯 주소를 끝까지 돌린다. 실제 API는 부르지 않는다."""

import io
import json
import urllib.error
from http.client import IncompleteRead

import accounts
import app as server
import config
import openpyxl
import pytest
from domains import DOMAINS
from fastapi.testclient import TestClient
from pipeline import extract

P1 = (config.ROOT / "samples" / "docs" / "P1.pdf").read_bytes()
ANSWER = json.loads((config.ROOT / "samples" / "answers" / "P1.json").read_text(encoding="utf-8"))["answer"]


class FakeAI:
    """정해 둔 답을 돌려주고 받은 요청을 모아 둔다. errors는 차례로 하나씩 낸다."""

    def __init__(self):
        self.sent, self.models, self.stop, self.text, self.errors = [], [], "STOP", json.dumps(ANSWER), []

    def __call__(self, model, body, seconds):
        self.sent.append(body)
        self.models.append(model)
        if self.errors:
            raise self.errors.pop(0)
        if self.text is None:  # 끝났다면서 내용이 없는 답
            return {"candidates": [{"finishReason": self.stop}]}
        return {
            "candidates": [{"finishReason": self.stop, "content": {"role": "model", "parts": [{"text": self.text}]}}],
            "usageMetadata": {"promptTokenCount": 7000, "candidatesTokenCount": 900},
        }


def http(status):
    return urllib.error.HTTPError("https://x", status, "m", None, None)


@pytest.fixture
def client(tmp_path, monkeypatch):
    server._recent.clear()
    monkeypatch.setattr(accounts, "DB", tmp_path / "t.db")
    return TestClient(server.app, raise_server_exceptions=False)


@pytest.fixture
def ai(monkeypatch):
    fake = FakeAI()
    monkeypatch.setenv(extract.KEY, "test")
    monkeypatch.setattr(extract, "_send", fake)
    return fake


def send(client, path, data=P1, **form):
    return client.post(path, files={"file": ("a.pdf", data)}, data=form)


def ask_ai(client, **change):
    masks = [{"page": 1, "box": m["box"]} for m in send(client, "/api/prepare").json()["pages"][0]["masks"]]
    return send(
        client, "/api/extract", **{"domain": "purchase", "masks": json.dumps(masks), "consent": "true", **change}
    )


def code(response):
    return response.status_code, response.json()["error"]["code"]


def test_health_describes_every_domain(client, monkeypatch):
    monkeypatch.delenv(extract.KEY, raising=False)
    r = client.get("/api/health")
    assert r.json()["ai"] is False
    assert list(r.json()["domains"]) == list(DOMAINS)
    assert "default-src 'self'" in r.headers["content-security-policy"]
    assert r.headers["cache-control"] == "no-store"


@pytest.mark.parametrize("domain", DOMAINS)
def test_sample_compare_export(client, domain):
    quotes = [f["values"] for f in client.get(f"/api/sample/{domain}").json()["files"]]
    body = {"domain": domain, "options": {}, "quotes": quotes}
    r = client.post("/api/compare", json=body)
    assert r.status_code == 200
    ranked = r.json()["ranked"]
    assert ranked
    for x in ranked:
        assert x["total"] == sum(amount for _, amount in x["lines"])
    book = openpyxl.load_workbook(io.BytesIO(client.post("/api/export", json=body).content))
    assert book.sheetnames[0] == "결과"


def test_extract_hides_personal_data(client, ai):
    r = ask_ai(client)
    assert r.status_code == 200
    assert r.json()["values"]["shipping"]["amount"]["status"] == "matched"
    text = "".join(p.get("text", "") for p in ai.sent[0]["contents"][0]["parts"])
    assert "[가림]" in text
    assert "@" not in text
    assert "010-" not in text


def test_extract_needs_consent_and_key(client, ai, monkeypatch):
    assert code(ask_ai(client, consent="false")) == (400, "CONSENT_REQUIRED")
    monkeypatch.delenv(extract.KEY)
    assert code(ask_ai(client)) == (503, "AI_OFF")
    assert ai.sent == []


@pytest.mark.parametrize(
    ("change", "want"),
    [
        ({"errors": [http(429), http(429)]}, (503, "AI_BUSY")),
        ({"errors": [http(503), http(503)]}, (503, "AI_BUSY")),
        ({"errors": [http(403)]}, (503, "AI_OFF")),
        ({"errors": [TimeoutError(), TimeoutError()]}, (504, "AI_TIMEOUT")),
        ({"errors": [urllib.error.URLError("c")]}, (503, "AI_OFF")),
        ({"stop": "MAX_TOKENS", "text": '{"ven'}, (502, "AI_OUTPUT")),
        ({"stop": "SAFETY", "text": ""}, (502, "AI_OUTPUT")),
        ({"text": "{}"}, (502, "AI_OUTPUT")),
        ({"text": None}, (502, "AI_OUTPUT")),
        ({"errors": [IncompleteRead(b""), IncompleteRead(b"")]}, (503, "AI_BUSY")),
    ],
)
def test_ai_failures(client, ai, change, want):
    vars(ai).update(change)
    if "errors" in change:
        ai.errors = list(change["errors"])
    assert code(ask_ai(client)) == want


def test_busy_model_is_replaced(client, ai):
    ai.errors = [http(429)]
    assert ask_ai(client).status_code == 200
    assert ai.models == [config.MODEL, config.FALLBACK_MODEL]


@pytest.mark.parametrize(
    ("data", "want"),
    [
        (b"\xd0\xcf\x11\xe0" + b"0" * 100, (415, "FILE_TYPE")),
        (P1[:300], (422, "PDF_BROKEN")),
        (b"%PDF-" + b"0" * (config.MAX_BYTES + 5), (413, "FILE_TOO_LARGE")),
    ],
    ids=["type", "broken", "large"],  # 없으면 10MB 자료가 테스트 이름이 된다
)
def test_bad_files(client, data, want):
    assert code(send(client, "/api/prepare", data)) == want


def test_limits(client, ai, monkeypatch):
    monkeypatch.setattr(server, "DAILY_LIMIT", 0)
    assert code(ask_ai(client)) == (429, "DAILY_LIMIT")
    assert ai.sent == []
    codes = [send(client, "/api/prepare").status_code for _ in range(config.PER_MINUTE)]
    assert codes[-1] == 429


def test_one_person_cannot_use_up_the_day(client, ai, monkeypatch):
    server._used.clear()
    monkeypatch.setattr(server, "CLIENT_IP_HEADER", "x-real")
    monkeypatch.setattr(server, "DAILY_LIMIT", 4)

    def ask(who):
        data = {"domain": "purchase", "masks": "[]", "consent": "true"}
        files = {"file": ("a.pdf", P1)}
        return client.post("/api/extract", files=files, data=data, headers={"x-real": who}).status_code

    assert [ask("가".encode()), ask("가".encode()), ask("가".encode()), ask("나".encode())] == [200, 200, 429, 200]


def test_bad_requests(client):
    blank = client.get("/api/health").json()["domains"]["purchase"]["blank"]
    assert code(client.post("/api/compare", json={"domain": "purchase", "quotes": [blank]})) == (
        422,
        "NOTHING_TO_COMPARE",
    )
    assert code(client.post("/api/compare", json={"domain": "zzz", "quotes": [blank]})) == (422, "BAD_REQUEST")
    blank["discount"] = {"value": -1, "status": "user"}
    assert code(client.post("/api/compare", json={"domain": "purchase", "quotes": [blank]})) == (422, "BAD_REQUEST")
    assert code(client.get("/api/none")) == (404, "NOT_FOUND")


def test_unexpected_error_does_not_log_the_document(client, monkeypatch, caplog):
    def broken(ask):
        raise RuntimeError("문서 내용")

    monkeypatch.setattr(server, "_compared", broken)
    assert code(client.post("/api/compare", json={"domain": "purchase", "quotes": [{}]})) == (500, "SERVER")
    assert "문서 내용" not in caplog.text
