"""부품표(BOM) 엑셀. 양식 세 가지를 쓰고, 다른 곳에서 만든 표도 읽는다."""

import io
import re
from typing import Annotated, Any, Literal

from openpyxl import Workbook
from openpyxl.cell.cell import ILLEGAL_CHARACTERS_RE
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.utils import get_column_letter
from pydantic import BaseModel, Field

from pipeline.check import read_count
from pipeline.read import Page

Form = Literal["electronic", "mechanical", "goods"]
Text = Annotated[str, Field(max_length=300)]
# 양식마다 (칸 이름, 값 이름, 너비)
FORMS: dict[str, tuple[str, list[tuple[str, str, int]]]] = {
    "electronic": (
        "전자 부품",
        [
            ("참조 번호", "ref", 14),
            ("품명", "name", 24),
            ("품번(MPN)", "mpn", 26),
            ("제조사", "maker", 18),
            ("규격", "spec", 28),
            ("수량", "qty", 8),
            ("단가", "price", 12),
            ("금액", "amount", 14),
            ("구매처", "shop", 18),
            ("구매 링크", "link", 40),
        ],
    ),
    "mechanical": (
        "기구·제작",
        [
            ("부품 번호", "ref", 14),
            ("품명", "name", 24),
            ("재질", "material", 16),
            ("치수(mm)", "spec", 22),
            ("가공", "process", 16),
            ("수량", "qty", 8),
            ("단가", "price", 12),
            ("금액", "amount", 14),
            ("비고", "note", 22),
        ],
    ),
    "goods": (
        "물품 구매",
        [
            ("품명", "name", 28),
            ("규격", "spec", 28),
            ("단위", "unit", 8),
            ("수량", "qty", 8),
            ("단가", "price", 12),
            ("금액", "amount", 14),
            ("구매처", "shop", 18),
            ("구매 링크", "link", 40),
            ("비고", "note", 24),
        ],
    ),
}
# 읽을 때 같은 뜻으로 보는 칸 이름. 띄어쓰기와 대소문자를 뺀 모양
NAMES = {
    "ref": r"참조번호|부품번호|reference|references|designator|refdes",
    "name": r"품명|품목|부품명|이름|자재명|name|item|description|value|comment",
    "mpn": r"품번|품번\(mpn\)|mpn|partnumber|manufacturerpartnumber|mfrpart#?|lcscpart#?",
    "maker": r"제조사|메이커|manufacturer|mfr",
    "spec": r"규격|사양|치수|치수\(mm\)|footprint|package|spec",
    "material": r"재질|재료|material",
    "process": r"가공|가공방법|process",
    "unit": r"단위|unit",
    "qty": r"수량|개수|qty|quantity",
    "price": r"단가|단가\(원\)|unitprice|price",
    "shop": r"구매처|판매처|supplier|vendor",
    "link": r"구매링크|링크|url|link|productlink",
    "note": r"비고|메모|note|notes|remark",
}

TOTAL = re.compile(r"(?i)합계|소계|총계|총액|공급가액|부가세|부가가치세|(sub|grand)?total|vat")
MAX_ITEMS = 500


class Item(BaseModel):
    ref: Text = ""
    name: Text = ""
    mpn: Text = ""
    maker: Text = ""
    spec: Text = ""
    material: Text = ""
    process: Text = ""
    unit: Text = ""
    shop: Text = ""
    note: Text = ""
    link: Annotated[str, Field(max_length=2000, pattern=r"^(https://[^\s]+)?$")] = ""
    qty: int = Field(1, ge=1, le=10_000_000)
    price: float | None = Field(None, ge=0, le=10**12, allow_inf_nan=False)  # 모르면 None. 0원으로 치지 않는다


class Sheet(BaseModel):
    form: Form
    title: Text = ""
    items: list[Item] = Field(min_length=1, max_length=MAX_ITEMS)


def workbook(sheet: Sheet) -> bytes:
    title, columns = FORMS[sheet.form]
    book = Workbook()
    ws = book.worksheets[0]
    ws.title = "부품표"
    _put(ws, 1, 1, f"부품표 ({title})  {sheet.title}".strip()).font = Font(bold=True, size=14)
    line = Side(style="thin", color="C8CCD0")
    head = ["번호", *(c[0] for c in columns)]
    for c, name in enumerate(head, 1):
        cell = _put(ws, 3, c, name)
        cell.font, cell.fill = Font(bold=True), PatternFill("solid", fgColor="F5F5F5")
        cell.border = Border(top=line, bottom=line)
        ws.column_dimensions[get_column_letter(c)].width = 6 if c == 1 else columns[c - 2][2]
    where = {key: get_column_letter(i) for i, (_, key, _) in enumerate(columns, 2)}
    for r, item in enumerate(sheet.items, 4):
        _put(ws, r, 1, r - 3)
        for c, (_, key, _) in enumerate(columns, 2):
            if key == "amount":
                if item.price is not None:  # 받은 사람이 수량을 고치면 금액도 바뀌게 수식으로 둔다
                    cell = ws.cell(r, c, f"={where['qty']}{r}*{where['price']}{r}")
                    cell.number_format = "#,##0"
                else:
                    _put(ws, r, c, "확인 필요")
            else:
                cell = _put(ws, r, c, getattr(item, key))
                if key == "link" and item.link:
                    cell.hyperlink, cell.font = item.link, Font(color="0563C1", underline="single")
    last = 3 + len(sheet.items)
    total = last + 1
    _put(ws, total, 1, "합계").font = Font(bold=True)
    cell = ws[f"{where['amount']}{total}"]
    cell.value = f"=SUM({where['amount']}4:{where['amount']}{last})"
    cell.number_format, cell.font = "#,##0", Font(bold=True)
    unknown = sum(i.price is None for i in sheet.items)
    _put(ws, total + 1, 1, "단가와 금액은 부가세를 뺀 값입니다.")
    if unknown:
        _put(ws, total + 2, 1, f"단가를 모르는 부품 {unknown}개는 합계에 없습니다.")
    ws.freeze_panes = "A4"
    ws.page_setup.orientation, ws.page_setup.paperSize = "landscape", ws.PAPERSIZE_A4
    out = io.BytesIO()
    book.save(out)
    return out.getvalue()


def _put(ws: Any, r: int, c: int, value: Any) -> Any:
    cell = ws.cell(r, c)
    if isinstance(value, (int, float)):
        cell.value, cell.number_format = value, "#,##0" if value == int(value) else "#,##0.0###"
    elif value:
        cell.value = ILLEGAL_CHARACTERS_RE.sub("", str(value))
        cell.data_type = "s"  # "="로 시작하는 글자가 수식이 되지 않게 한다
        cell.alignment = Alignment(vertical="top")
    return cell


def parse(pages: list[Page]) -> tuple[list[dict[str, Any]], int]:
    """칸 이름 줄을 찾아 그 아래를 부품으로 읽는다. (부품, 수량을 못 읽었거나 넘쳐서 뺀 줄 수)"""
    for page in pages:
        for i, row in enumerate(page.rows):
            heads = _heads(row)
            if "qty" in heads.values() and {"name", "mpn"} & set(heads.values()):
                lines = [got for line in page.rows[i + 1 :] if (got := _named(line, heads))]
                items = [x.model_dump() for x in map(_item, lines) if x][:MAX_ITEMS]
                return items, len(lines) - len(items)
    return [], 0


def _heads(row: list[dict[str, str]]) -> dict[str, str]:
    out: dict[str, str] = {}
    for cell in row:
        name = re.sub(r"\s", "", cell["text"]).lower()
        key = next((k for k, p in NAMES.items() if re.fullmatch(p, name)), None)
        if key and key not in out.values():
            out[re.sub(r"\d", "", cell["cell"])] = key
    return out


def _named(line: list[dict[str, str]], heads: dict[str, str]) -> dict[str, str] | None:
    """품명이나 품번이 있는 줄. 합계 줄, 빈 줄, 설명 줄은 None."""
    got = {heads[col]: c["text"][:2000] for c in line if (col := re.sub(r"\d", "", c["cell"])) in heads}
    name = got["name"] = got.get("name") or got.get("mpn", "")
    return got if name and not TOTAL.fullmatch(re.sub(r"\s", "", name)) else None


def _item(got: dict[str, str]) -> Item | None:
    many, price = got.pop("qty", ""), _number(got.pop("price", ""))
    qty = _number(many) or read_count(many)  # "3.0", "10개"
    if not qty or qty < 1 or qty != int(qty) or qty > 10_000_000:
        return None
    got = {k: v if k == "link" else v[:300] for k, v in got.items()}
    if not re.fullmatch(r"https://\S+", got.get("link", "")):
        got.pop("link", None)
    return Item(**got, qty=int(qty), price=price if price is not None and price <= 10**12 else None)


def _number(text: str) -> float | None:
    s = re.sub(r"[,\s₩원]", "", text)
    return float(s) if re.fullmatch(r"\d{1,15}(\.\d{1,6})?", s) else None
