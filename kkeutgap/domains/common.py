"""네 분야가 함께 쓰는 형식과 계산 도구. 파일, 그림, API를 모른다."""

from dataclasses import dataclass, field
from functools import cache
from typing import Annotated, Any, Literal, get_args, get_origin

from pydantic import BaseModel, Field, create_model

MAX_TERM = 120  # 약정은 120개월까지 받는다

Unit = Literal["won", "thousand_won", "ten_thousand_won"]  # 문서의 금액 단위
Vat = Literal["separate", "included", "unknown"]  # 부가세 별도, 포함, 모름
State = Literal["included", "separate", "not_mentioned"]  # 포함, 별도, 언급 없음


class Found(BaseModel):
    """AI가 문서에서 옮겨 적은 값. 문서에 없으면 셋 다 null."""

    raw: str | None
    quote: str | None
    page: int | None


class Band(BaseModel):
    """기간별로 달라지는 값: 월 요금, 위약금률."""

    from_month: int
    to_month: int
    value: Found


Amount = Annotated[int, Field(ge=0, le=10**12)] | Annotated[float, Field(ge=0, le=10**12, allow_inf_nan=False)]
Text = Annotated[str, Field(max_length=1000)]


class Cell(BaseModel):
    """원문과 대조를 마친 값. 화면과 서버가 이 형식으로 주고받는다."""

    value: Amount | Annotated[str, Field(max_length=40)] | None = None
    raw: Text | None = None
    quote: Text | None = None
    page: int | None = None
    box: tuple[float, float, float, float] | None = None  # 왼쪽, 아래, 오른쪽, 위
    cell: Annotated[str, Field(max_length=80)] | None = None  # 엑셀 칸 주소
    status: Literal["matched", "check", "missing", "user"] = "missing"


@cache
def cells(schema: type[BaseModel]) -> type[BaseModel]:
    """AI 형식에서 Found 자리를 Cell로 바꾼 형식. X와 X_quote 짝은 Cell 하나가 된다."""

    def swap(t: Any) -> Any:
        if t in (Found, Cell):  # blank()은 이미 바꾼 형식을 다시 넣는다
            return Cell
        if get_origin(t) is list:
            return Annotated[list[swap(get_args(t)[0])], Field(max_length=200)]  # type: ignore[misc]
        if isinstance(t, type) and issubclass(t, BaseModel):
            return cells(t)
        if t is str:
            return Text
        if t == str | None:
            return Text | None
        return t

    names = schema.model_fields
    parts: dict[str, Any] = {
        name: (Cell if f"{name}_quote" in names else swap(info.annotation), ...)
        for name, info in names.items()
        if not name.endswith("_quote")
    }
    return create_model(schema.__name__, **parts)


def blank(schema: type[BaseModel]) -> dict[str, Any]:
    """직접 입력을 시작할 빈 값."""
    out: dict[str, Any] = {}
    for name, info in cells(schema).model_fields.items():
        t = info.annotation
        if t is Cell:
            out[name] = Cell().model_dump()
        elif get_origin(t) is list:
            out[name] = []
        elif isinstance(t, type) and issubclass(t, BaseModel):
            out[name] = blank(t)
        elif get_origin(t) is Literal:
            options = get_args(t)
            out[name] = next((o for o in ("not_mentioned", "unknown") if o in options), options[0])
        else:
            out[name] = None
    return out


def every_cell(q: Any) -> list[Cell]:
    if isinstance(q, Cell):
        return [q]
    if isinstance(q, list):
        return [c for x in q for c in every_cell(x)]
    if isinstance(q, BaseModel):
        return [c for name in type(q).model_fields for c in every_cell(getattr(q, name))]
    return []


def known(cell: Cell) -> Any:
    """계산에 쓸 수 있는 값. 원문에서 찾았거나 사람이 확인한 것만."""
    return cell.value if cell.status in ("matched", "user") else None


def number(cell: Cell) -> int | float | None:
    value = known(cell)
    return value if isinstance(value, (int, float)) else None


def read_value(cell: Cell) -> int | float | None:
    """확인 전 값까지 포함한 숫자. 검산에만 쓴다."""
    return cell.value if isinstance(cell.value, (int, float)) else None


def won(x: float) -> int:
    """원 단위 반올림. 0 이상만 넣는다."""
    return int(x + 0.5)


def at(bands: list[tuple[int, int, float]], m: int) -> float:
    """m개월째에 해당하는 구간의 값."""
    for first, last, value in bands:
        if first <= m <= last:
            return value
    raise ValueError(f"{m}개월 구간이 없음")


def joined(bands: list, end: int) -> bool:
    """구간이 1개월부터 end개월까지 빈 곳과 겹침 없이 이어지는가."""
    need = 1
    for b in sorted(bands, key=lambda b: b.from_month):
        if b.from_month != need or b.to_month < b.from_month:
            return False
        need = b.to_month + 1
    return need > end


def spans(bands: list, end: int, top: float = 10**12) -> list[tuple[int, int, float]] | None:
    """계산에 쓸 구간. 이어지지 않거나 모르는 값이 있으면 None."""
    values = [number(b.value) for b in bands]
    if not joined(bands, end) or any(v is None or v > top for v in values):
        return None
    return [(b.from_month, b.to_month, v) for b, v in zip(bands, values, strict=True) if v is not None]


def months_of(cell: Cell) -> int | None:
    """약정 개월. 1~120을 벗어나면 모르는 값으로 본다."""
    value = number(cell)
    return int(value) if value is not None and value == int(value) and 1 <= value <= MAX_TERM else None


def josa(word: str, pair: str = "이가") -> str:
    """받침에 맞는 조사를 붙인다. 한글로 끝나지 않으면 '이(가)'처럼 둘 다 적는다."""
    code = ord(word[-1]) - 0xAC00 if word else -1
    if not 0 <= code < 11172:
        return f"{word}{pair[0]}({pair[1]})"
    return word + pair[0 if code % 28 else 1]


@dataclass
class Total:
    """총액은 늘 lines의 합이다."""

    lines: list[tuple[str, int]] = field(default_factory=list)
    unknown: list[str] = field(default_factory=list)  # 금액을 모르는 항목
    cases: list[tuple[str, str]] = field(default_factory=list)  # 조건을 몰라 총액이 갈림: (이름, 문장)
    notes: list[str] = field(default_factory=list)
    pending: int = 0  # 사람이 아직 확인하지 않은 값의 수

    @property
    def known(self) -> int:
        return sum(amount for _, amount in self.lines)

    @property
    def fixed(self) -> bool:
        return not (self.unknown or self.cases or self.pending)

    def add(self, name: str, cell: Cell, *, needed: bool) -> None:
        """확인된 금액이면 줄로 더하고, 아니면 이유를 적는다."""
        amount = number(cell)
        if amount:
            self.lines.append((name, won(amount)))
        elif amount is None and needed:
            self.unknown.append(name)
        elif amount is None and cell.status == "missing":
            self.notes.append(f"{josa(name, '은는')} 문서에 없어 더하지 않았습니다.")


def row(key: str, label: str, kind: str = "won", **more: Any) -> dict[str, Any]:
    """값 확인 표의 한 줄. 화면은 이것을 보고 표를 그린다."""
    return {"key": key, "label": label, "kind": kind, **more}


VAT_CHOICES = {"included": "포함", "separate": "별도"}
