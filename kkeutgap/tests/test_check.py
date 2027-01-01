"""숫자 읽기, 원문 대조, 검산."""

import copy
import ctypes
import json

import pytest
from config import ROOT
from domains import DOMAINS
from pipeline.check import check, locate, numbers, read_count, read_km, read_months, read_percent, read_won, vat_word
from pipeline.mask import HIDDEN, find, hide
from pipeline.mask import Mask
from pipeline.read import read


@pytest.mark.parametrize(
    ("raw", "unit", "value"),
    [
        ("1,800,000원", "won", 1_800_000),
        ("₩ 65,000", "won", 65_000),
        ("38만 5천원", "won", 385_000),
        ("1.2억", "won", 120_000_000),
        ("310만", "won", 3_100_000),
        ("1억 2,000만원", "won", 120_000_000),
        ("185", "thousand_won", 185_000),
        ("38만 5천원", "thousand_won", 385_000),
        ("무료", "won", 0),
        ("-50,000", "won", None),
        ("별도 문의", "won", None),
        ("삼백십만원정", "won", None),
        ("", "won", None),
    ],
)
def test_read_won(raw, unit, value):
    assert read_won(raw, unit) == value


@pytest.mark.parametrize(
    ("read_one", "raw", "value"),
    [
        (read_months, "60개월", 60),
        (read_months, "5년", 60),
        (read_months, "4년 6개월", 54),
        (read_months, "60", None),
        (read_percent, "30%", 30.0),
        (read_percent, "12.5 퍼센트", 12.5),
        (read_percent, "300%", None),
        (read_count, "10 EA", 10),
        (read_count, "1,200개", 1200),
        (read_count, "약간", None),
        (read_km, "20,000km", 20_000),
        (read_km, "2만km", 20_000),
        (read_km, "주행거리 무제한", "무제한"),
    ],
)
def test_read_other_units(read_one, raw, value):
    assert read_one(raw) == value


def test_locate_ignores_spaces():
    text = "품 목\n배 송 비  110,000 원"
    start, count = locate(text, "배송비 110,000원")
    assert text[start : start + count] == "배 송 비  110,000 원"
    assert locate(text, "설치비") is None
    assert locate(text, " ") is None


def test_part_of_a_longer_number_is_not_found():
    """'110,000'에서 '10,000'만 옮겨 오면 찾지 못한 것으로 본다."""
    assert numbers("배송비 110,000원", "10,000") == []
    assert numbers("배송비 110,000원", "110") == []
    assert len(numbers("배송비 110,000원", "110,000")) == 1


@pytest.mark.parametrize(
    ("text", "word"),
    [
        ("부가세 별도", "separate"),
        ("부가세 10% 별도", "separate"),
        ("VAT 포함", "included"),
        ("부가세 미포함", "separate"),
        ("V.A.T 불포함", "separate"),
        ("배송비 별도", None),
    ],
)
def test_vat_word(text, word):
    assert vat_word(text) == word


def chars(text):
    return [(c, None if c.isspace() else (i * 10.0, 0.0, i * 10.0 + 8, 10.0)) for i, c in enumerate(text)]


def test_personal_data_is_found_and_hidden():
    text = "담당자 홍길동 010-1234-5678\n합계 3,100,000원"
    found = find(chars(text), 1)
    assert {"이름·주소·계좌", "전화번호"} <= {m["type"] for m in found}
    left = "".join(c for c, _ in hide(chars(text), [Mask(page=1, box=m["box"]) for m in found]))
    assert HIDDEN in left
    assert "홍길동" not in left
    assert "5678" not in left
    assert "3,100,000원" in left


@pytest.mark.parametrize("text", ["단가 1,010,1234,5678", "담당자\n합계 3,100,000원", "계좌번호\n품목"])
def test_nothing_personal_is_left_alone(text):
    assert find(chars(text), 1) == []


@pytest.mark.parametrize(
    "secret",
    ["9812311234567", "981231-1234567", "+82 10-1234-5678", "010 - 1234 - 5678", "0507-1234-5678", "5123456789012345"],
)
def test_personal_numbers_without_usual_marks_are_found(secret):
    assert find(chars(f"가 {secret} 나"), 1)


def test_every_cell_of_a_split_value_is_hidden():
    """엑셀에서 전화번호가 세 칸에 나뉘어 있으면 세 칸을 모두 가린다."""
    split = [("010", "B1"), ("1234", "C1"), ("5678", "D1")]
    cells = [(c, at) for text, at in split for c in [*text, "\t"]]
    cells = [(c, None if c == "\t" else at) for c, at in cells]
    assert {m["cell"] for m in find(cells, 1)} == {"B1", "C1", "D1"}


# 예시 문서로 보는 대조와 검산


def load(doc):
    path = next((ROOT / "samples" / "docs").glob(f"{doc}.*"))
    saved = json.loads((ROOT / "samples" / "answers" / f"{doc}.json").read_text(encoding="utf-8"))
    return DOMAINS[saved["domain"]], saved["answer"], read(path.read_bytes())[1]


def judged(domain, answer, pages):
    return check(domain, domain.schema.model_validate(answer), pages)


def test_right_answer_is_matched():
    values, warnings = judged(*load("P1"))
    assert values["shipping"]["amount"]["value"] == 110_000
    assert values["shipping"]["amount"]["status"] == "matched"
    assert values["shipping"]["amount"]["box"]
    assert values["vat"]["value"] == "separate"
    assert warnings == []


@pytest.mark.parametrize("raw", ["10,000", "120,000"])
def test_wrong_number_is_not_matched(raw):
    """문구는 문서에 있는데 숫자를 잘못 옮긴 경우."""
    domain, answer, pages = load("P1")
    wrong = copy.deepcopy(answer)
    wrong["shipping"]["amount"]["raw"] = raw
    values, _ = judged(domain, wrong, pages)
    assert values["shipping"]["amount"]["status"] == "check"


def test_only_a_discount_may_be_written_with_a_minus():
    """할인 칸의 "-50,000"은 5만 원 할인이다. 다른 칸의 음수는 더하지 않고 사람에게 넘긴다."""
    domain, answer, pages = load("P1")
    minus = {"raw": "-50,000", "quote": "할인 -50,000", "page": 1}
    changed = copy.deepcopy(answer)
    changed["discount"] = changed["items"][0]["amount"] = minus
    values, _ = judged(domain, changed, pages)
    assert (values["discount"]["value"], values["items"][0]["amount"]["value"]) == (50_000, None)


def test_invented_quote_is_not_matched():
    domain, answer, pages = load("P3")
    wrong = copy.deepcopy(answer)
    wrong["install"] = {
        "state": "separate",
        "vat": "included",
        "amount": {"raw": "50,000", "quote": "설치비 50,000원", "page": 1},
    }
    values, _ = judged(domain, wrong, pages)
    assert values["install"]["amount"]["status"] == "check"


def test_wrong_vat_choice_is_not_matched():
    domain, answer, pages = load("P1")
    wrong = {**copy.deepcopy(answer), "vat": "included"}
    assert judged(domain, wrong, pages)[0]["vat"]["status"] == "check"


def test_sum_mismatch_is_reported():
    """P4는 4 x 120,000이 460,000원으로 적혀 있다."""
    values, warnings = judged(*load("P4"))
    assert any("480,000" in w and "460,000" in w for w in warnings)
    assert values["items"][0]["amount"]["status"] == "check"


@pytest.mark.parametrize("doc", ["G5", "W5"])
def test_scans_are_left_to_people(doc):
    values, warnings = judged(*load(doc))
    assert '"matched"' not in json.dumps(values)
    assert any("사진이나 스캔" in w for w in warnings)


def test_pdf_opens_where_long_is_64_bits(monkeypatch):
    """리눅스 서버는 long이 8바이트다. PDFium은 int를 받는다."""
    monkeypatch.setattr(ctypes, "c_long", ctypes.c_longlong)
    assert load("P1")[2][0].has_text
