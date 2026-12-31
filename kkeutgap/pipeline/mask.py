"""개인정보를 찾고 가린다. 글자는 [가림]으로 바꾸고 그림에는 검은 칸을 칠한다."""

import re
from collections.abc import Sequence
from typing import Any

from PIL import Image, ImageDraw
from pydantic import BaseModel, Field, FiniteFloat

from config import MAX_PAGES

HIDDEN = "[가림]"
PLATE = "가나다라마거너더러머버서어저고노도로모보소오조구누두루무부수우주바사아자배하허호국합육해공"
PII = {
    # 줄표가 없으면 앞 여섯 자리가 날짜일 때만 본다
    "주민등록번호": r"(?<!\d)(?:\d{6}\s*-\s*|\d\d(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01]) ?)[1-8]\d{6}(?!\d)",
    "전화번호": r"(?<!\d)(?<!\d[,.])(?:\+82[-.\s]?\(?0?\)?|0)(?:50\d|\d{1,2})[-.)\s]{0,3}\d{3,4}[-.\s]{0,3}\d{4}(?!\d)",
    "이메일": r"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+",
    "카드번호": r"(?<!\d)(?:\d{4}[-\s]\d{4}[-\s]\d{4}[-\s]\d{4}|[2-9]\d{15})(?!\d)",
    "사업자등록번호": r"(?<!\d)\d{3}-\d{2}-\d{5}(?!\d)",
    "차량번호": rf"(?<!\d)\d{{2,3}}\s?[{PLATE}]\s?\d{{4}}(?!\d)",
    "이름·주소·계좌": r"(?:성명|이름|담당자?+|계약자|예금주|주소|계좌(?:번호)?+)[^\S\r\n]*[:：]?[^\S\r\n]*(\S[^\r\n]{0,40})",
}

Box = tuple[float, float, float, float]  # 왼쪽, 아래, 오른쪽, 위
Spot = Box | str | None  # 글자의 자리: PDF는 사각형, 엑셀은 칸 주소
Chars = list[tuple[str, Spot]]


class Mask(BaseModel):
    """가릴 자리 하나. PDF와 사진은 box, 엑셀은 cell."""

    page: int = Field(ge=1, le=MAX_PAGES)
    box: tuple[FiniteFloat, FiniteFloat, FiniteFloat, FiniteFloat] | None = None
    cell: str | None = Field(None, max_length=10)


def around(spots: Sequence[Spot], pad: float = 0.0) -> Box | None:
    """글자 자리들을 모두 덮는 사각형."""
    boxes = [s for s in spots if isinstance(s, tuple)]
    if not boxes:
        return None
    left, bottom, right, top = zip(*boxes, strict=True)
    return min(left) - pad, min(bottom) - pad, max(right) + pad, max(top) + pad


def find(chars: Chars, page: int) -> list[dict[str, Any]]:
    """개인정보로 보이는 자리. 한 값이 두 줄이나 여러 칸에 걸치면 나눈다."""
    text = "".join(c for c, _ in chars)
    spans: dict[tuple[int, int], str] = {}
    for kind, pattern in PII.items():
        for m in re.finditer(pattern, text):
            start, end = m.span(m.lastindex or 0)
            for line in re.finditer(r"[^\r\n]+", text[start:end]):
                spans.setdefault((start + line.start(), start + line.end()), kind)
    places: list[tuple[str, dict[str, Any]]] = []
    for (start, end), kind in sorted(spans.items()):
        spots = [s for _, s in chars[start:end] if s]
        names = [s for s in dict.fromkeys(spots) if isinstance(s, str)]
        if names:  # 이름은 길이를 몰라 옆 칸의 금액까지 가릴 수 있으므로 첫 칸만 가린다
            places += [(kind, {"cell": s}) for s in (names[:1] if kind.startswith("이름") else names)]
        elif spots:
            places.append((kind, {"box": around(spots, pad=2.0)}))
    once = [p for i, p in enumerate(places) if p[1] not in [q[1] for q in places[:i]]]
    return [{"id": f"{page}-{i}", "type": kind, **where} for i, (kind, where) in enumerate(once)]


def _covers(mask: Mask, spot: Spot) -> bool:
    if isinstance(spot, str):
        return mask.cell == spot
    if spot is None or mask.box is None:
        return False
    x, y = (spot[0] + spot[2]) / 2, (spot[1] + spot[3]) / 2
    left, bottom, right, top = mask.box
    return left <= x <= right and bottom <= y <= top


def hide(chars: Chars, masks: list[Mask]) -> Chars:
    """칠한 칸 안의 글자를 빼고, 이어진 만큼 [가림] 하나로 바꾼다."""
    out: Chars = []
    hidden = False
    for c, spot in chars:
        hit = any(_covers(m, spot) for m in masks)
        if hit and not hidden:
            out += [(h, None) for h in HIDDEN]
        if not hit:
            out.append((c, spot))
        hidden = hit
    return out


def paint(image: Image.Image, masks: list[Mask], scale: float) -> None:
    """그림에 검은 칸을 칠한다. 좌표의 원점은 왼쪽 아래라 위아래를 뒤집는다."""
    draw = ImageDraw.Draw(image)
    for m in masks:
        if m.box:
            left, bottom, right, top = m.box
            x0, x1 = sorted((left * scale, right * scale))
            y0, y1 = sorted((image.height - top * scale, image.height - bottom * scale))
            draw.rectangle((x0, y0, x1, y1), fill="black")
