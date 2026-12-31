"""AI가 옮긴 값을 원문과 대조하고 검산한다. 화면도 AI도 모른다."""

import re
import unicodedata
from types import ModuleType
from typing import Any

from pydantic import BaseModel

from domains.common import MAX_TERM, Found, cells, every_cell

from .read import Page

UNIT = {"won": 1, "thousand_won": 1_000, "ten_thousand_won": 10_000}
UNIT_NAME = {"won": "원", "thousand_won": "천원", "ten_thousand_won": "만원"}
UNIT_IN_TEXT = re.compile(r"단위[\s:：(]*(천|만)?\s*원")
MONEY = re.compile(r"(?:(\d+(?:\.\d+)?)억)?(?:(\d+(?:\.\d+)?)만)?(?:(\d+(?:\.\d+)?)천)?(\d+)?")
LABEL = re.compile(r"[^\d\s.,₩원만천억%]")  # 문구에 항목 이름이 있는지 보는 글자
FREE = re.compile(r"포함|무료|무상|서비스|면제|없음")
AMOUNT_LIKE = re.compile(r"\d[\d,]{3,}|\d\s*[만천]\s*원")
VAT_WORD = re.compile(
    r"(?:부가가치세|부가세|V\.?A\.?T\.?)[은는이가]?\s*(?:10\s*%)?[^가-힣\d]{0,6}(불포함|미포함|별도|제외|포함)", re.I
)
# 고른 값마다 근거 문구에 있어야 하는 말과 있으면 안 되는 말
SUPPORT = {
    "included": r"포함",
    "separate": r"별도|불포함|미포함|제외|공급가|세액",
    "transfer": r"소유권|이전|귀속|양도",
    "return": r"반납|반환|회수",
    "yes": r"선납",
    "no": r"선납",
}
AGAINST = {"included": r"별도|불포함|미포함|제외", "separate": r"(?<![불미])포함"}
MAX_TEXT = 1000


def read_won(raw: str, unit: str = "won") -> int | None:
    s = re.sub(r"[,\s₩원]", "", unicodedata.normalize("NFKC", raw))
    if re.fullmatch(r"없음|무료|무상|면제", s):
        return 0
    m = MONEY.fullmatch(s)
    if not s or not m:
        return None  # "별도 문의", "삼백십만원정", "-50,000"은 사람에게 넘김
    eok, man, cheon, rest = m.groups()
    if eok or man or cheon:
        return round(float(eok or 0) * 10**8 + float(man or 0) * 10**4 + float(cheon or 0) * 10**3 + int(rest or 0))
    return int(rest) * UNIT[unit]


def read_months(raw: str) -> int | None:  # "60개월", "5년", "4년 6개월"
    m = re.fullmatch(r"(?:(\d+)년)?(?:(\d+)개월)?", re.sub(r"\s", "", raw))
    if not m or not any(m.groups()):
        return None  # 단위가 없는 "60"은 사람에게 넘김
    return int(m[1] or 0) * 12 + int(m[2] or 0)


def read_percent(raw: str) -> float | None:
    m = re.fullmatch(r"(\d+(?:\.\d+)?)(?:%|퍼센트|프로)?", re.sub(r"\s", "", unicodedata.normalize("NFKC", raw)))
    return float(m[1]) if m and float(m[1]) <= 100 else None


def read_count(raw: str) -> int | None:  # "10", "10개", "10 EA"
    m = re.fullmatch(r"([\d,]+)(?:[가-힣]{1,2}|[A-Za-z]{1,4})?", re.sub(r"\s", "", raw))
    digits = m[1].replace(",", "") if m else ""
    return int(digits) if digits else None


def read_km(raw: str) -> int | str | None:  # "20,000km", "2만km", "무제한"
    s = re.sub(r"\s", "", unicodedata.normalize("NFKC", raw))
    if "무제한" in s:
        return "무제한"
    return read_won(re.sub(r"(?i)km|킬로(미터)?", "", s))


READ: dict[str, Any] = {"months": read_months, "percent": read_percent, "count": read_count, "km": read_km}


def locate(page_text: str, needle: str) -> tuple[int, int] | None:
    """띄어쓰기를 무시하고 찾아 (시작, 글자 수)를 돌려준다."""
    keep = [i for i, c in enumerate(page_text) if not c.isspace()]
    hay = "".join(page_text[i] for i in keep)
    pin = "".join(needle.split())
    start = hay.find(pin) if pin else -1
    if start < 0:
        return None
    first, last = keep[start], keep[start + len(pin) - 1]
    return first, last - first + 1


def numbers(text: str, raw: str) -> list[re.Match[str]]:
    """text 안의 raw. 앞뒤에 다른 숫자가 이어지면 다른 값으로 본다."""
    body = r"\s*".join(map(re.escape, raw.split()))
    return list(re.finditer(rf"(?<![\d.,]){body}(?![.,]?\d)", text)) if body else []


def vat_word(text: str) -> str | None:
    m = VAT_WORD.search(text)
    return None if not m else "included" if m[1] == "포함" else "separate"


def check(domain: ModuleType, found: BaseModel, pages: list[Page]) -> tuple[dict[str, Any], list[str]]:
    """원문 대조와 검산을 마친 값, 사람에게 보여 줄 안내."""
    job = _Check(found, pages)
    values = job.model(found, "won")
    if hasattr(domain, "fill"):
        domain.fill(values)
    q = cells(domain.schema).model_validate(values)
    warnings = job.warnings()
    for text, doubtful in domain.audit(q):
        warnings.append(text)
        for cell in doubtful:
            if cell.status == "matched":
                cell.status = "check"
    if all(c.value is None for c in every_cell(q)):
        warnings.append("읽어 낸 값이 없습니다. 고른 분야가 맞는지 확인해 주세요.")
    return q.model_dump(), warnings


class _Check:
    def __init__(self, found: Any, pages: list[Page]):
        self.pages = {p.page: p for p in pages}
        self.texts = {p.page: p.text for p in pages if p.has_text}
        self.unit = found.money_unit
        self.vat = getattr(found, "vat", None)
        said = {
            ("thousand_won" if m[1] == "천" else "ten_thousand_won") if m[1] else "won"
            for text in self.texts.values()
            for m in UNIT_IN_TEXT.finditer(text)
        }
        self.unit_doubt = bool(self.texts) and (said or {"won"}) != {self.unit}

    def warnings(self) -> list[str]:
        out = []
        if len(self.texts) < len(self.pages):
            out.append("사진이나 스캔한 쪽은 글자를 자동으로 대조할 수 없습니다. 그림을 보며 확인해 주세요.")
        if self.unit_doubt:
            out.append(f"금액 단위를 '{UNIT_NAME[self.unit]}'으로 읽었는데 문서의 표시와 맞는지 확인하지 못했습니다.")
        return out

    # 형식을 따라 내려가며 바꾸기

    def model(self, node: BaseModel, kind: str) -> dict[str, Any]:
        names = type(node).model_fields
        out: dict[str, Any] = {}
        for name, info in names.items():
            if name.endswith("_quote"):
                continue
            value = getattr(node, name)
            if f"{name}_quote" in names:
                out[name] = self.choice(value, getattr(node, f"{name}_quote"))
            else:
                marks = [m for m in info.metadata if m in READ or m == "discount"]
                out[name] = self.convert(value, marks[0] if marks else kind)
        if "state" in names and "amount" in names:
            self.state(node, out)
        return out

    def convert(self, value: Any, kind: str) -> Any:
        if isinstance(value, Found):
            return self.judge(value, kind)
        if isinstance(value, BaseModel):
            return self.model(value, kind)
        if isinstance(value, list):
            return [self.convert(v, kind) for v in value]
        return value[:MAX_TEXT] if isinstance(value, str) else value

    # 값 하나 판정하기

    def find(self, needle: str, page: int | None) -> tuple[int, int, int] | None:
        """(쪽, 시작, 글자 수). AI가 적은 쪽부터 찾고 없으면 다른 쪽도 본다."""
        for n in sorted(self.texts, key=lambda n: n != page):
            span = locate(self.texts[n], needle)
            if span:
                return n, *span
        return None

    def cell(self, value: Any, raw: str | None, quote: str | None, page: int | None, status: str) -> dict[str, Any]:
        return {
            "value": value,
            "raw": raw and raw[:MAX_TEXT],
            "quote": quote and quote[:MAX_TEXT],
            "page": page if page in self.pages else None,
            "status": status,
        }

    def place(self, spot: tuple[int, int, int], raw: str | None = None) -> dict[str, Any]:
        """화면에서 잘라 보여 줄 자리. 엑셀은 숫자가 있는 칸을 가리킨다."""
        page, start, count = spot
        inside = numbers(self.texts[page][start : start + count], raw) if raw and self.pages[page].rows else []
        if inside:
            start, count = start + inside[0].start(), 1
        return {"page": page, **self.pages[page].place(start, count)}

    def value(self, raw: str, quote: str, kind: str) -> Any:
        if kind in READ:
            value = READ[kind](raw)
        else:  # 표는 천원 단위여도 "110,000원"이라고 적힌 값은 원이다
            spelled = "원" in raw or re.search(re.escape(raw.strip()) + r"\s*원", quote)
            if kind == "discount":  # 깎는 금액은 "-50,000", "▲50,000"처럼 적기도 한다
                raw = raw.lstrip("-−－△▲₩ ")
            value = read_won(raw, "won" if spelled else self.unit)
        return None if isinstance(value, (int, float)) and value > 10**12 else value

    def judge(self, found: Found, kind: str) -> dict[str, Any]:
        quote = found.quote or ""
        spot = self.find(quote, found.page)
        if found.raw is None:
            out = self.cell(None, None, found.quote, found.page, "missing")
            return out | (self.place(spot) if spot else {})
        value = self.value(found.raw, quote, kind)
        out = self.cell(value, found.raw, found.quote, found.page, "check")
        if spot and LABEL.search(quote) and numbers(quote, found.raw):
            in_range = kind != "months" or value is not None and 1 <= value <= MAX_TERM
            if value is not None and in_range and not (kind in ("won", "discount") and self.unit_doubt):
                out["status"] = "matched"
            return out | self.place(spot, found.raw)
        text = self.texts.get(found.page or 0, "")
        alone = numbers(text, found.raw)  # 그 숫자가 한 번만 나올 때만 자리를 알려 준다
        if len(alone) == 1:
            out |= self.place((found.page or 0, alone[0].start(), alone[0].end() - alone[0].start()))
        return out

    def choice(self, value: str, quote: str | None) -> dict[str, Any]:
        """포함·별도처럼 고른 값. 근거 문구가 원문에 있고 말이 맞아야 matched."""
        if value == "unknown":
            return self.cell(None, None, None, None, "missing")
        spot = self.find(quote or "", None)
        backed = re.search(SUPPORT.get(value, "$^"), quote or "") and not re.search(
            AGAINST.get(value, "$^"), quote or ""
        )
        out = self.cell(value, None, quote, None, "matched" if spot and backed else "check")
        return out | (self.place(spot) if spot else {})

    def state(self, node: Any, out: dict[str, Any]) -> None:
        """포함이면 0원, 금액이 있으면 별도로 맞춘다."""
        amount, quote = out["amount"], node.amount.quote or ""
        if node.state == "included" and not (amount["value"] == 0 and amount["status"] == "matched"):
            sure = (
                amount["raw"] is None
                and self.find(quote, node.amount.page)
                and FREE.search(quote)
                and not re.search(AGAINST["included"], quote)
                and not AMOUNT_LIKE.search(quote)
            )
            amount |= {"value": 0, "status": "matched" if sure else "check"}
        elif node.state == "not_mentioned" and amount["raw"] is not None:
            out["state"] = "separate"
        if "vat" in out and amount["value"]:  # 근거가 없는 부가세 판단은 모르는 것으로 둔다
            out["vat"] = vat_word(quote) or (node.vat if node.vat == self.vat else "unknown")
