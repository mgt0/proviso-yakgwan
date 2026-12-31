"""비교 결과를 엑셀 파일로 만든다. 문서에서 온 글자가 수식으로 실행되지 않게 모두 글자로 고정한다."""

import io
from types import ModuleType
from typing import Any

from openpyxl import Workbook
from openpyxl.cell.cell import ILLEGAL_CHARACTERS_RE
from openpyxl.styles import Alignment, Font
from openpyxl.utils import get_column_letter
from openpyxl.worksheet.properties import PageSetupProperties
from openpyxl.worksheet.worksheet import Worksheet

from compare import vendor_names
from domains.common import Cell

STATUS = {"matched": "원문과 일치", "check": "확인 필요", "missing": "문서에 없음", "user": "직접 확인"}
UNIT = {"won": "원", "months": "개월", "percent": "%", "km": "km"}
VAT = {"included": "원(부가세 포함)", "separate": "원(부가세 별도)"}
MADE_WITH = "AI가 읽은 값을 사용자가 확인한 결과입니다. 계약하기 전에 원본 문서와 업체에 다시 확인해 주세요."

Line = tuple[str, Any, str, Cell | None]  # 항목, 값, 단위, 원문이 붙은 값


def _one(r: dict[str, Any], v: Any) -> list[Line]:
    return [(r["label"], v.value, UNIT[r["kind"]], v)]


def _text(r: dict[str, Any], v: Any) -> list[Line]:
    return [(r["label"], ", ".join(v) if isinstance(v, list) else v, "", None)]


def _choice(r: dict[str, Any], v: Any) -> list[Line]:
    return [(r["label"], r["choices"].get(v.value), "", v)]


def _bands(r: dict[str, Any], v: Any) -> list[Line]:
    return [
        (f"{r['label']} {b.from_month}~{b.to_month}개월", b.value.value, UNIT[r.get("unit", "won")], b.value) for b in v
    ]


def _items(r: dict[str, Any], v: Any) -> list[Line]:
    return [
        (f"{i.name} {name}", cell.value, unit, cell)
        for i in v
        for name, unit, cell in (("수량", "", i.qty), ("단가", "원", i.unit_price), ("줄 합계", "원", i.amount))
    ]


def _extra(r: dict[str, Any], v: Any) -> list[Line]:
    return [(r["label"], v.amount.value, VAT.get(v.vat, "원") if v.amount.value else "원", v.amount)]


def _extras(r: dict[str, Any], v: Any) -> list[Line]:
    return [(r["names"].get(i.key, i.label), i.amount.value, "원", i.amount) for i in v]


KINDS = {
    "text": _text,
    "list": _text,
    "choice": _choice,
    "bands": _bands,
    "items": _items,
    "extra": _extra,
    "extras": _extras,
}


def _chosen(domain: ModuleType, opt: Any, months: int | None) -> list[str]:
    """어떤 조건으로 계산했는지."""
    out = [f"사용 기간: {months}개월"] if months else []
    for r in domain.options:
        value = getattr(opt, r["key"])
        if r["kind"] == "choice":
            out.append(f"{r['label']}: {r['choices'][value]}")
        elif r["kind"] == "skip" and value:
            out.append(f"{r['label']}: {', '.join(value)}")
        elif value and r["kind"] in UNIT:
            out.append(f"{r['label']}: {value:,}{UNIT[r['kind']]}")
    return out


def _put(ws: Worksheet, line: list[Any], bold: bool = False) -> None:
    n = ws.max_row + 1 if ws.max_row > 1 or ws["A1"].value is not None else 1
    for c, value in enumerate(line, 1):
        cell = ws.cell(n, c)
        if isinstance(value, (int, float)):
            cell.value = value
            cell.number_format = "#,##0" if value == int(value) else "#,##0.0#"
        elif value:
            cell.value = ILLEGAL_CHARACTERS_RE.sub("", str(value))
            cell.data_type = "s"
            cell.alignment = Alignment(wrap_text=len(line) > 1, vertical="top")
        cell.font = Font(bold=bold)


def _sheet(book: Workbook, title: str, widths: list[int]) -> Worksheet:
    ws = book.create_sheet(title)
    for i, width in enumerate(widths, 1):
        ws.column_dimensions[get_column_letter(i)].width = width
    ws.page_setup.orientation = "landscape"
    ws.page_setup.paperSize = ws.PAPERSIZE_A4
    ws.page_setup.fitToHeight = 0
    ws.sheet_properties.pageSetUpPr = PageSetupProperties(fitToPage=True)
    return ws


def _summary(ws: Worksheet, domain: ModuleType, opt: Any, result: dict[str, Any]) -> None:
    _put(ws, [f"프로비소 비교 결과: {domain.title}"], bold=True)
    for text in [*_chosen(domain, opt, result["months"]), result["headline"], result["close"]]:
        if text:
            _put(ws, [text])
    _put(ws, [" "])
    _put(ws, ["순위", "업체", "총액(원)", "1위와 차이(원)", "설명"], bold=True)
    for r in result["ranked"]:
        _put(ws, [r["rank"], r["vendor"], r["total"], r["diff"], " ".join(r["notes"])])
    for w in result["waiting"]:
        _put(ws, ["순위 보류", w["vendor"], w["known"], None, " ".join([w["text"], *w["notes"]])])
    _put(ws, [" "])
    for text in [*result["notes"], *result["caution"], MADE_WITH]:
        _put(ws, [text])
    if result["months"]:
        _put(ws, [" "])
        bases = result["baselines"]
        _put(ws, ["개월", *result["monthly"], *(f"{b['label']}({name})" for name, b in bases.items())], bold=True)
        columns = [*result["monthly"].values(), *(b["values"] for b in bases.values())]
        for m in range(1, max(map(len, columns)) + 1):
            _put(ws, [m, *(c[m - 1] if m <= len(c) and c[m - 1] is not None else "" for c in columns)])


def workbook(domain: ModuleType, quotes: list[Any], opt: Any, result: dict[str, Any]) -> bytes:
    book = Workbook()
    book.remove(book.worksheets[0])
    _summary(_sheet(book, "결과", [12, 22, 18, 18, 70]), domain, opt, result)

    ws = _sheet(book, "계산 내역", [22, 46, 18])
    _put(ws, ["업체", "항목", "금액(원)"], bold=True)
    for v in [*result["ranked"], *result["waiting"]]:
        for name, amount in v["lines"]:
            _put(ws, [v["vendor"], name, amount])
        _put(ws, [v["vendor"], "총액" if "total" in v else "확인된 합계", v.get("total", v.get("known"))], bold=True)

    ws = _sheet(book, "확인한 값", [22, 32, 18, 18, 14, 50, 12])
    _put(ws, ["업체", "항목", "값", "단위", "상태", "원문 문구", "원문 위치"], bold=True)
    for vendor, q in zip(vendor_names(quotes), quotes, strict=True):
        for r in domain.rows:
            for label, value, unit, cell in KINDS.get(r["kind"], _one)(r, getattr(q, r["key"])):
                where = (
                    [
                        STATUS[cell.status],
                        cell.quote,
                        " ".join(filter(None, [f"{cell.page}쪽" if cell.page else None, cell.cell])),
                    ]
                    if cell
                    else []
                )
                _put(ws, [vendor, label, value, unit if value is not None else None, *where])

    ws = _sheet(book, "물어볼 것", [22, 90])
    _put(ws, ["업체", "질문"], bold=True)
    for question in result["questions"]:
        _put(ws, [question["vendor"], question["text"]])

    out = io.BytesIO()
    book.save(out)
    return out.getvalue()
