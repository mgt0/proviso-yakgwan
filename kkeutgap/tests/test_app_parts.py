"""앱이 쓰는 주소: 약관 풀이, 코치, 부품 검색, 부품표, 계정. 밖으로 나가는 부름은 모두 가짜다."""

import datetime
import io
import json
import os
import subprocess
import sys

import accounts
import app as server
import bom
import config
import openpyxl
import parts
import pytest
from fastapi.testclient import TestClient
from pipeline import policy, read, terms
from PIL import Image

ELEVEN = """<?xml version="1.0" encoding="EUC-KR"?><ProductSearchResponse><Products><Product>
<ProductName>멀티탭 6구</ProductName><ProductPrice>11000</ProductPrice><Seller>가상상점</Seller><Delivery>무료</Delivery>
<DetailPageUrl>http://www.11st.co.kr/products/1?a=1&b=2</DetailPageUrl></Product></Products></ProductSearchResponse>"""
MOUSER = {
    "Errors": [],
    "SearchResults": {
        "Parts": [
            {
                "ManufacturerPartNumber": "ESP32-WROOM-32E-N4",
                "Description": "WiFi Modules",
                "AvailabilityInStock": "1,200",
                "Min": "1",
                "Mult": "1",
                "ProductDetailUrl": "https://www.mouser.com/x",
                "PriceBreaks": [{"Quantity": 10, "RawPrice": 4.1, "Currency": "USD"}, {"Quantity": 1, "RawPrice": 5}],
            }
        ]
    },
}

LCSC = {
    "components": [
        {"lcsc": 7950, "mfr": "LM358", "subcategory": "OpAmp", "stock": 50, "price": "1-99:0.5,100-:0.4,bad"},
        {"lcsc": None, "mfr": "x"},
    ]
}


def answer(url, body=None):
    """주소마다 다른 가짜 응답."""
    if url.startswith(parts.LCSC):
        return json.dumps(LCSC).encode()
    if url.startswith(parts.MOUSER):
        return json.dumps(MOUSER).encode()
    if url.startswith(parts.ELEVEN):
        return ELEVEN.encode("cp949")
    return json.dumps({"date": "2026-12-30", "rates": {"KRW": 1000}}).encode()


@pytest.fixture
def client(tmp_path, monkeypatch):
    server._recent.clear()
    parts._search.cache_clear()
    parts._rate.cache_clear()
    monkeypatch.setattr(accounts, "DB", tmp_path / "t.db")
    return TestClient(server.app, raise_server_exceptions=False)


def code(r):
    return r.status_code, r.json()["error"]["code"]


def test_sample_terms_keep_only_quotes_found_in_the_file(client):
    d = client.get("/api/terms/sample").json()
    assert [c["article"] for c in d["clauses"] if c["status"] == "check"] == ["제11조"]
    assert {k: v["value"] for k, v in d["facts"].items()} == {
        "fee": 660000,
        "penalty": 10,
        "daily": 10000,
        "term": 12,
        "notice": 7,
    }
    assert [c["known"] for c in d["coach"]] == [True, True, True, False]


def test_photo_clause_is_not_called_missing():
    """사진에는 대조할 글자가 없다. 글자가 있는 쪽에서 못 찾은 것과 다르게 적는다."""
    clause = {
        "article": "제9조",
        "topic": "해지",
        "title": "t",
        "easy": "e",
        "quote": "없는 문장",
        "first": True,
        "ask": None,
    }
    blank = {"raw": None, "quote": None, "page": None}
    found = terms.Terms.model_validate(
        {"company": None, "clauses": [{**clause, "page": n} for n in (1, 2, 9)], **dict.fromkeys(terms.READ, blank)}
    )
    pages = [read.Page(1, 1, 1, [], False), read.Page(2, 1, 1, [("가", None)], True)]
    assert [c["status"] for c in terms.check(found, pages)["clauses"]] == ["photo", "check", "check"]


def test_clause_left_out_by_ai_comes_back_from_the_numbers():
    """AI가 하루 공제를 계산 칸에만 옮기고 조항에서 빠뜨려도 화면과 코치가 본다."""
    saved = json.loads((config.ROOT / "samples" / "answers" / "T1.json").read_text(encoding="utf-8"))["answer"]
    pages = read.read((config.ROOT / "samples" / "docs" / "T1.pdf").read_bytes())[1]
    whole = terms.check(terms.Terms.model_validate(saved), pages)["clauses"]
    assert len(whole) == len(saved["clauses"])  # 이미 있는 조항은 두 번 넣지 않는다
    saved["clauses"] = [c for c in saved["clauses"] if "10,000원" not in c["quote"]]
    (back,) = [c for c in terms.check(terms.Terms.model_validate(saved), pages)["clauses"] if "10,000원" in c["quote"]]
    assert (back["status"], back["first"], back["page"]) == ("matched", True, 2)
    assert "10,000원" in back["easy"]


def test_left_out_clause_needs_a_real_amount_and_looks_at_the_number():
    """위약금 0%를 "위약금을 내요"로 바꾸지 않고, 앞부분만 옮긴 조항은 금액을 담은 것으로 치지 않는다."""
    line = "그만두면 위약금은 0%이며 하루 9,000원을 공제한다"
    half = {"article": "제1조", "topic": "t", "title": "t", "easy": "e", "quote": "그만두면 위약금은 0%", "page": 1}
    none = {"raw": None, "quote": None, "page": None}
    facts = dict.fromkeys(terms.READ, none) | {
        "penalty": {"raw": "0%", "quote": "위약금은 0%이며", "page": 1},
        "daily": {"raw": "9,000원", "quote": line, "page": 1},
    }
    found = terms.Terms.model_validate({"company": None, "clauses": [{**half, "first": True, "ask": None}], **facts})
    got = terms.check(found, [read.Page(1, 1, 1, [(c, None) for c in line], True)])
    assert got["facts"]["penalty"]["value"] == 0
    assert [c["title"] for c in got["clauses"]] == ["t", "그만두면 다닌 날만큼 빼요"]


def test_coach_list_numbers_cannot_be_read_as_article_numbers(monkeypatch):
    """목록 9번이 제6조일 때 AI가 제9조라는 뜻으로 9를 적으면 엉뚱한 조항을 근거로 보여 준다."""
    clauses = [{"article": f"제{n}조", "quote": f"문장 {n}", "page": 1} for n in (9, 5, 14)]

    def fake(system, contents, schema):
        given = json.loads(system.split("약관 조항:\n")[1])
        assert not {g["number"] for g in given} & set(range(1, 100))
        return schema(known=True, answer="빼요", steps=[], clause=given[0]["number"]), None

    monkeypatch.setattr(terms, "ask", fake)
    assert terms.coach(clauses, [{"role": "user", "text": "q"}])[0]["source"]["article"] == "제9조"


def test_coach_answer_without_clause_is_not_known():
    a = terms.Answer(known=True, answer="돼요", steps=[terms.Step(label="a", amount="1원")], clause=9)
    assert terms.answered(a, [{"article": "제1조", "quote": "q", "page": 1}]) == {
        "known": False,
        "answer": "돼요",
        "steps": [],
        "source": None,
    }


def test_long_answers_fit_the_next_question():
    """AI가 길게 적어도 그 조항과 답을 다음 질문에 그대로 실어 보낼 수 있다."""
    clause = {"topic": "t", "title": "t", "easy": "e", "first": True, "ask": None, "page": 1}
    blank = {"raw": None, "quote": None, "page": None}
    long = {**clause, "article": "가" * 100, "quote": "가" * 3000}
    found = terms.Terms.model_validate({"company": None, "clauses": [long], **dict.fromkeys(terms.READ, blank)})
    got = terms.check(found, [read.Page(1, 1, 1, [("가", None)] * 3000, True)])["clauses"][0]
    assert got["status"] == "matched"
    server.Proof.model_validate({k: got[k] for k in ("article", "quote", "page")})
    found.clauses[0].article = None  # 번호가 없는 약관
    assert terms.check(found, [read.Page(1, 1, 1, [], True)])["clauses"][0]["article"] is None
    answer = terms.answered(terms.Answer(known=False, answer="가" * 3000, steps=[], clause=None), [])["answer"]
    server.Said(role="assistant", text=answer)


def test_question_hides_contacts_but_keeps_words():
    assert terms.clean("담당자에게 뭐라고 해요?") == "담당자에게 뭐라고 해요?"
    hidden = terms.clean("이름: 홍길동\n010-1234-5678 a@b.co")
    assert "홍길동" not in hidden and "1234" not in hidden and "@" not in hidden


def test_search_brings_links(client, monkeypatch):
    for key in parts.KEYS.values():
        monkeypatch.delenv(key, raising=False)
    monkeypatch.setattr(parts, "_get", answer)
    assert code(client.post("/api/parts", json={"word": "멀티탭", "shop": "goods"})) == (503, "PARTS_OFF")
    free = client.post("/api/parts", json={"word": "lm358", "shop": "electronic"}).json()
    assert (free["source"], [p["link"] for p in free["parts"]]) == (
        "LCSC",
        ["https://www.lcsc.com/product-detail/C7950.html"],
    )
    for key in parts.KEYS.values():
        monkeypatch.setenv(key, "secret")
    both = client.post("/api/parts", json={"word": "esp32", "shop": "electronic"}).json()
    chip = both["parts"][1]
    assert (both["source"], both["missing"]) == ("LCSC · Mouser", [])
    assert (chip["link"], chip["stock"], chip["prices"][0]["qty"]) == ("https://www.mouser.com/x", 1200, 1)
    assert chip["prices"][0]["price"] == 5000 and chip["prices"][0]["was"] == {"price": 5, "currency": "USD"}
    tap = client.post("/api/parts", json={"word": "멀티탭", "shop": "goods"}).json()["parts"][0]
    assert tap["link"] == "https://www.11st.co.kr/products/1?a=1&b=2"
    assert (tap["prices"][0]["price"], tap["with_vat"], tap["shop"]) == (11000, True, "11번가 가상상점")


def test_price_without_rate_stays_in_dollars(client, monkeypatch):
    def no_rate(url, body=None):
        if "KRW" in url or "er-api" in url:
            raise OSError
        return answer(url, body)

    monkeypatch.delenv(parts.KEYS["electronic"], raising=False)
    monkeypatch.setattr(parts, "_get", no_rate)
    found = client.post("/api/parts", json={"word": "lm358", "shop": "electronic"}).json()
    assert found["rates"] == {}
    assert found["parts"][0]["prices"][0] == {"qty": 1, "price": 0.5, "currency": "USD"}


def test_sample_policy_matches_and_drops_unseen_amount(client):
    holds = client.get("/api/policy/sample").json()["holds"]
    assert [h["status"] for h in holds] == ["matched"] * 5
    hold = {"name": "가", "amount": "9억원", "key": None, "quote": "가 1억원", "page": 1}
    page = read.Page(1, 1, 1, [(c, None) for c in "가 1억원"], False)
    found = policy.Policy.model_validate({"company": None, "until": None, "holds": [hold]})
    assert policy.check(found, [page])["holds"][0]["amount"] is None


def test_pasted_text_hides_contacts():
    text = "이름: 홍길동\n전화 010-1234-5678\n제1조".encode()
    _, pages = read.read(text)
    masks = [read.Mask.model_validate({"page": 1, "cell": f["cell"]}) for f in pages[0].found]
    hidden = read.read(text, masks)[1][0].text
    assert "홍길동" not in hidden and "5678" not in hidden and "제1조" in hidden


def test_join_makes_one_pdf(client):
    out = io.BytesIO()
    Image.new("RGB", (60, 80), "white").save(out, "PNG")
    many = [("file", ("a.png", out.getvalue()))] * 2
    r = client.post("/api/join", files=many)
    assert r.status_code == 200 and len(read.read(r.content)[1]) == 2
    assert code(client.post("/api/join", files=[*many, ("file", ("a.txt", b"abc"))]))[1] == "FILE_TYPE"


@pytest.mark.parametrize("form", ["electronic", "goods"])
def test_bom_file_keeps_links_and_reads_back(client, form):
    items = [
        {"name": "가", "qty": 3, "price": 100, "link": "https://a.example/1"},
        {"name": "=1+1", "qty": 2},
    ]
    r = client.post("/api/bom", json={"form": form, "items": items})
    ws = openpyxl.load_workbook(io.BytesIO(r.content)).active
    links = [c.hyperlink.target for row in ws.iter_rows() for c in row if c.hyperlink]
    assert links == ["https://a.example/1"]
    assert [c.data_type for c in ws[5] if c.value == "=1+1"] == ["s"]
    back = client.post("/api/bom/read", files={"file": ("b.xlsx", r.content)}).json()["items"]
    assert [(i["name"], i["qty"], i["price"], i["link"]) for i in back] == [
        ("가", 3, 100, "https://a.example/1"),
        ("=1+1", 2, None, ""),
    ]
    bad = {"form": form, "items": [{"name": "가", "link": "javascript:alert(1)"}]}
    assert code(client.post("/api/bom", json=bad)) == (422, "BAD_REQUEST")


def test_bom_rows_left_out_are_counted(client):
    book = openpyxl.Workbook()
    for row in [("품명", "수량"), ("가", "10개"), ("나", "10 EA"), ("다", "적당히"), ("합계", 20), *[("라", 1)] * 500]:
        book.active.append(row)
    out = io.BytesIO()
    book.save(out)
    got = client.post("/api/bom/read", files={"file": ("b.xlsx", out.getvalue())}).json()
    assert [i["qty"] for i in got["items"][:3]] == [10, 10, 1]
    assert (len(got["items"]), got["skipped"]) == (500, 3)


def test_unknown_price_is_not_zero():
    ws = openpyxl.load_workbook(io.BytesIO(bom.workbook(bom.Sheet(form="goods", items=[bom.Item(name="가")])))).active
    assert "확인 필요" in [c.value for c in ws[4]]


def test_account_records_and_logout(client):
    who = {"email": "a@example.com", "password": "12345678"}
    head = {"Authorization": "Bearer " + client.post("/api/signup", json=who).json()["token"]}
    other = {
        "Authorization": "Bearer " + client.post("/api/signup", json={**who, "email": "b@example.com"}).json()["token"]
    }
    made = client.post("/api/records", json={"kind": "quote", "title": "t", "body": {"a": 1}}, headers=head).json()[
        "id"
    ]
    assert client.get("/api/records", headers=other).json() == []
    stolen = {"id": made, "kind": "quote", "title": "x", "body": {}}
    assert code(client.post("/api/records", json=stolen, headers=other)) == (404, "RECORD_GONE")
    assert code(client.post("/api/login", json={**who, "password": "wrongwrong"})) == (401, "LOGIN_WRONG")
    assert code(client.post("/api/delete-account", json={"password": "wrongwrong"}, headers=head)) == (
        401,
        "LOGIN_WRONG",
    )
    client.post("/api/logout", json={}, headers=head)
    assert code(client.get("/api/me", headers=head)) == (401, "LOGIN_REQUIRED")


def test_made_up_address_does_not_escape_the_limit(client):
    codes = [
        client.post("/api/prepare", files={"file": b"x"}, headers={"X-Forwarded-For": f"10.0.0.{i}"}).status_code
        for i in range(config.PER_MINUTE + 1)
    ]
    assert codes[-1] == 429


def test_public_server_answers_only_the_app_and_has_no_accounts(tmp_path):
    ask = """
from app import app
from fastapi.testclient import TestClient
c = TestClient(app)
for origin in ("https://app.example", "https://evil.example"):
    print(c.get("/api/health", headers={"Origin": origin}).headers.get("access-control-allow-origin"))
print(c.post("/api/signup", json={}).status_code)
"""
    env = {**os.environ, "APP_ORIGIN": "https://app.example", "DB_PATH": str(tmp_path / "a.db")}
    done = subprocess.run(
        [sys.executable, "-c", ask], cwd=config.ROOT, env=env, capture_output=True, text=True, check=True
    )
    assert done.stdout.split() == ["https://app.example", "None", "404"]


def test_daily_count_survives_restart(client):
    day = datetime.date(2026, 12, 31)
    assert [accounts.spend(day, 2) for _ in range(3)] == [True, True, False]
    assert accounts.spend(day + datetime.timedelta(days=1), 2)


def test_new_password_ends_other_sessions(client):
    who = {"email": "a@example.com", "password": "12345678"}
    old = {"Authorization": "Bearer " + client.post("/api/signup", json=who).json()["token"]}
    wrong = {"password": "wrongwrong", "new": "87654321"}
    assert code(client.post("/api/password", json=wrong, headers=old)) == (401, "LOGIN_WRONG")
    r = client.post("/api/password", json={"password": "12345678", "new": "87654321"}, headers=old)
    assert client.get("/api/me", headers={"Authorization": "Bearer " + r.json()["token"]}).status_code == 200
    assert code(client.get("/api/me", headers=old)) == (401, "LOGIN_REQUIRED")
    assert code(client.post("/api/login", json=who)) == (401, "LOGIN_WRONG")


def test_login_locks_after_many_misses(client, monkeypatch):
    monkeypatch.setattr(accounts, "MAX_FAILS", 2)
    who = {"email": "a@example.com", "password": "12345678"}
    client.post("/api/signup", json=who)
    for _ in range(2):
        client.post("/api/login", json={**who, "password": "wrongwrong"})
    assert code(client.post("/api/login", json=who)) == (429, "LOGIN_LOCKED")
