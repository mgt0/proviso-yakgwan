"""파일을 쪽마다 글자, 글자의 자리, 그림으로 바꾼다. AI를 모른다."""

import ctypes
import datetime
import io
import re
import threading
import zipfile
from collections.abc import Callable
from dataclasses import dataclass, field
from typing import Any

import openpyxl
import pypdfium2
import pypdfium2.raw as pdfium
from openpyxl.utils import get_column_letter
from PIL import Image, ImageOps

from config import MAX_BYTES, MAX_CELLS, MAX_PAGES, MAX_PIXELS, MAX_TEXT, MAX_UNZIPPED

from .mask import PII, Chars, Mask, around, find, hide, paint

LOCK = threading.Lock()  # ponytail: PDFium은 동시에 부를 수 없어 한 번에 한 파일만 읽는다. 느리면 프로세스를 늘린다
LONG_SIDE = 2000  # AI에 보내는 그림의 긴 쪽 화소
FEW_LETTERS = 20  # 이보다 글자가 적은 쪽은 스캔으로 본다
PDF_LOCKED = (4, 5)  # PDFium 오류 번호: 암호, 지원하지 않는 보안 방식


class FileError(Exception):
    def __init__(self, code: str, message: str | None = None):
        super().__init__(code)
        self.code, self.message = code, message


@dataclass
class Page:
    page: int
    width: float
    height: float
    chars: Chars  # 가린 뒤의 글자와 자리
    has_text: bool
    jpeg: bytes | None = None  # 가린 뒤의 그림. 엑셀은 없음
    rows: list[list[dict[str, str]]] = field(default_factory=list)  # 엑셀 표
    title: str | None = None  # 엑셀 시트 이름
    found: list[dict[str, Any]] = field(default_factory=list)  # 찾은 개인정보

    @property
    def text(self) -> str:
        return "".join(c for c, _ in self.chars)

    def place(self, start: int, count: int) -> dict[str, Any]:
        """글자 start부터 count개가 있는 자리."""
        spots = [s for _, s in self.chars[start : start + count] if s]
        if spots and isinstance(spots[0], str):
            return {"cell": spots[0]}
        return {"box": around(spots)}


def read(data: bytes, masks: list[Mask] | None = None) -> tuple[str, list[Page]]:
    """파일 종류와 쪽들. masks를 주면 그 자리를 가린다."""
    if len(data) > MAX_BYTES:
        raise FileError("FILE_TOO_LARGE")
    masks = masks or []
    with LOCK:
        if b"%PDF-" in data[:1024]:
            return "pdf", _pdf(data, masks)
        if data.startswith((b"\x89PNG\r\n\x1a\n", b"\xff\xd8\xff")):
            return "image", _photo(data, masks)
        if data.startswith(b"PK\x03\x04"):
            return "xlsx", _excel(data, masks)
    return "text", _plain(data, masks)


def _plain(data: bytes, masks: list[Mask]) -> list[Page]:
    """붙여 넣은 글. 한 줄이 한 행이고, 개인정보만 따로 가릴 수 있게 그 자리에서 칸을 나눈다."""
    try:
        text = data.decode("utf-8-sig")
    except UnicodeDecodeError as e:
        raise FileError("FILE_TYPE") from e
    if not text.strip() or re.search(r"[\x00-\x08\x0e-\x1f]", text):
        raise FileError("FILE_TYPE")
    lines = [line for line in text.splitlines() if line.strip()]
    if len(text) > MAX_TEXT or len(lines) > MAX_CELLS:
        raise FileError("FILE_TOO_LARGE", f"글이 너무 깁니다. {MAX_TEXT:,}자까지 나눠서 넣어 주세요.")
    chars: Chars = []
    rows = []
    for r, line in enumerate(lines, 1):
        cuts = {0, len(line)}
        for pattern in PII.values():
            for m in re.finditer(pattern, line):
                cuts.update(m.span(m.lastindex or 0))
        edges = sorted(cuts)
        row = []
        for c, (start, end) in enumerate(zip(edges, edges[1:], strict=False), 1):
            cell = f"{get_column_letter(c)}{r}"
            row.append({"cell": cell, "text": line[start:end]})
            chars += [(ch, cell) for ch in line[start:end]]
        rows.append(row)
        chars.append(("\n", None))
    return [Page(1, 0, 0, hide(chars, masks), has_text=True, rows=rows, found=find(chars, 1))]


def join(files: list[bytes]) -> bytes:
    """사진과 PDF 여러 개를 순서대로 PDF 하나로 묶는다. 그 뒤는 파일 하나와 똑같이 다룬다."""
    with LOCK:
        merged = pypdfium2.PdfDocument.new()
        try:
            for data in files:
                if data.startswith((b"\x89PNG\r\n\x1a\n", b"\xff\xd8\xff")):
                    out = io.BytesIO()
                    _picture(data).save(out, "PDF", resolution=150, quality=85)
                    data = out.getvalue()
                elif b"%PDF-" not in data[:1024]:
                    raise FileError("FILE_TYPE", "여러 개를 한 번에 올릴 때는 사진과 PDF만 됩니다.")
                part = pypdfium2.PdfDocument(data)
                try:
                    if len(merged) + len(part) > MAX_PAGES:
                        raise FileError("TOO_MANY_PAGES")
                    merged.import_pages(part)
                finally:
                    part.close()
            out = io.BytesIO()
            merged.save(out)
        except pypdfium2.PdfiumError as e:
            raise FileError("PDF_LOCKED" if e.err_code in PDF_LOCKED else "PDF_BROKEN") from e
        finally:
            merged.close()
    if len(out.getvalue()) > MAX_BYTES:
        raise FileError("FILE_TOO_LARGE")
    return out.getvalue()


def _jpeg(image: Image.Image, masks: list[Mask], scale: float) -> bytes:
    paint(image, masks, scale)
    out = io.BytesIO()
    image.save(out, "JPEG", quality=85)
    return out.getvalue()


def _pdf(data: bytes, masks: list[Mask]) -> list[Page]:
    try:
        pdf = pypdfium2.PdfDocument(data)
    except pypdfium2.PdfiumError as e:
        raise FileError("PDF_LOCKED" if e.err_code in PDF_LOCKED else "PDF_BROKEN") from e
    try:
        if len(pdf) > MAX_PAGES:
            raise FileError("TOO_MANY_PAGES")
        pdf.init_forms()  # 입력 칸에 적힌 값도 그림에 나오게
        return [_pdf_page(pdf[i], i + 1, [m for m in masks if m.page == i + 1]) for i in range(len(pdf))]
    except pypdfium2.PdfiumError as e:
        raise FileError("PDF_BROKEN") from e
    finally:
        pdf.close()


def _pdf_page(page: pypdfium2.PdfPage, n: int, masks: list[Mask]) -> Page:
    width, height = page.get_size()
    scale = min(150 / 72, LONG_SIDE / max(width, height))
    image = page.render(scale=scale).to_pil().convert("RGB")
    chars = _letters(page, _on_screen(page, width, height))
    return Page(
        n,
        width,
        height,
        hide(chars, masks),
        has_text=sum(s is not None for _, s in chars) >= FEW_LETTERS,
        jpeg=_jpeg(image, masks, scale),
        found=find(chars, n),
    )


def _letters(page: pypdfium2.PdfPage, on_screen: Callable[..., Any]) -> Chars:
    text = page.get_textpage()
    chars: Chars = []
    for i in range(text.count_chars()):
        code = pdfium.FPDFText_GetUnicode(text.raw, i)
        c = {0: " ", 2: "-"}.get(code) or ("?" if 0xD800 <= code < 0xE000 or code > 0x10FFFF else chr(code))
        chars.append((c, None if c.isspace() else on_screen(*text.get_charbox(i, loose=True))))
    return chars


def _on_screen(page: pypdfium2.PdfPage, width: float, height: float) -> Callable[..., Any]:
    """PDF 안의 좌표를 눈에 보이는 쪽의 좌표로 바꾼다. 옆으로 돌려 저장한 쪽도 맞는다."""

    def point(x: float, y: float) -> tuple[float, float]:
        a, b = ctypes.c_long(), ctypes.c_long()
        pdfium.FPDF_PageToDevice(page.raw, 0, 0, round(width * 100), round(height * 100), 0, x, y, a, b)
        return a.value / 100, height - b.value / 100

    (ox, oy), (xx, xy), (yx, yy) = point(0, 0), point(1000, 0), point(0, 1000)

    def turn(x: float, y: float) -> tuple[float, float]:
        return (ox + ((xx - ox) * x + (yx - ox) * y) / 1000, oy + ((xy - oy) * x + (yy - oy) * y) / 1000)

    def convert(left: float, bottom: float, right: float, top: float) -> tuple[float, float, float, float]:
        (x0, y0), (x1, y1) = turn(left, bottom), turn(right, top)
        return min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1)

    return convert


def _photo(data: bytes, masks: list[Mask]) -> list[Page]:
    image = _picture(data)
    return [Page(1, image.width, image.height, [], has_text=False, jpeg=_jpeg(image, masks, 1.0))]


def _picture(data: bytes) -> Image.Image:
    too_big = FileError("FILE_TOO_LARGE", "사진이 너무 큽니다. 크기를 줄여서 다시 올려 주세요.")
    try:
        image: Image.Image = Image.open(io.BytesIO(data), formats=["JPEG", "PNG"])
        if image.width * image.height > MAX_PIXELS:
            raise too_big
        image = ImageOps.exif_transpose(image)  # 휴대폰 사진의 방향을 맞춤
        if image.mode != "RGB":  # 투명한 곳은 흰색으로
            image = image.convert("RGBA")
            white = Image.new("RGBA", image.size, "white")
            image = Image.alpha_composite(white, image).convert("RGB")
        image.thumbnail((LONG_SIDE, LONG_SIDE))
    except Image.DecompressionBombError as e:
        raise too_big from e
    except (OSError, SyntaxError, ValueError) as e:
        raise FileError("PDF_BROKEN") from e
    return image


def _excel(data: bytes, masks: list[Mask]) -> list[Page]:
    try:
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            if "xl/workbook.xml" not in z.namelist():
                raise FileError("FILE_TYPE")
            if sum(i.file_size for i in z.infolist()) > MAX_UNZIPPED:
                raise _too_much()
        values = openpyxl.load_workbook(io.BytesIO(data), read_only=True, data_only=True)
        formulas = openpyxl.load_workbook(io.BytesIO(data), read_only=True)
        sheets = [ws for ws in values.worksheets if ws.sheet_state == "visible"]
        if len(sheets) > MAX_PAGES:
            raise FileError("TOO_MANY_PAGES")
        left = [MAX_CELLS]
        return [
            _sheet(ws, formulas[ws.title], n, [m for m in masks if m.page == n], left) for n, ws in enumerate(sheets, 1)
        ]
    except FileError:
        raise
    except Exception as e:  # openpyxl은 깨진 파일에서 여러 종류의 예외를 낸다
        raise FileError("PDF_BROKEN") from e


def _too_much() -> FileError:
    return FileError("FILE_TOO_LARGE", "엑셀 내용이 너무 많습니다. 견적이 적힌 시트만 남겨 다시 올려 주세요.")


def _sheet(ws: Any, formulas: Any, n: int, masks: list[Mask], left: list[int]) -> Page:
    chars: Chars = []
    rows = []
    seen = 0
    for r, (row, source) in enumerate(zip(ws.iter_rows(), formulas.iter_rows(), strict=False), 1):
        line = []
        seen += len(row)
        for c, (cell, origin) in enumerate(zip(row, source, strict=False), 1):
            text = _cell_text(cell, origin)
            if text:
                line.append({"cell": f"{get_column_letter(c)}{r}", "text": text})
        left[0] -= len(line)
        if left[0] < 0 or seen > MAX_CELLS * 60:
            raise _too_much()
        if line:
            rows.append(line)
            for i, item in enumerate(line):
                chars += [("\t", None)] * (i > 0) + [(ch, item["cell"]) for ch in item["text"]]
            chars.append(("\n", None))
    return Page(n, 0, 0, hide(chars, masks), has_text=True, rows=rows, title=ws.title, found=find(chars, n))


def _cell_text(cell: Any, origin: Any) -> str:
    """엑셀에 보이는 모양에 가깝게 적는다: 쉼표, %, 날짜."""
    value, style = cell.value, str(getattr(cell, "number_format", "") or "")
    if value is None:
        return "[계산값 없는 수식]" if getattr(origin, "data_type", "") == "f" else ""
    if isinstance(value, datetime.datetime):
        return value.strftime("%Y-%m-%d")
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        if "%" in style:
            return f"{round(value * 100, 4):g}%"
        number = round(value, 6)
        number = int(number) if number == int(number) else number
        return f"{number:,}" if "," in style else str(number)
    return " ".join(str(value).split())
