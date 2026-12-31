"""결혼 스드메: 패키지 기본가에 따로 받는 항목을 더한다."""

from typing import Any, Literal

from pydantic import BaseModel, Field

from .common import VAT_CHOICES, Cell, Found, State, Total, Unit, josa, known, number, row, won

title = "결혼 스드메"
hint = "패키지 기본가와 추가금 안내가 적힌 쪽을 함께 올려 주세요."
close = "촬영 구성과 원본 제공 범위도 비교해 보세요."
caution: list[str] = []

# 문서에 없어도 늘 물어보는 다섯 항목
ITEMS = {
    "photo_files": "원본 사진 파일",
    "dress_fitting": "드레스 피팅비",
    "early_start": "이른 시간 메이크업비",
    "helper": "헬퍼비",
    "album": "앨범 추가비",
}


class WeddingItem(BaseModel):
    key: Literal["photo_files", "dress_fitting", "early_start", "helper", "album", "other"]
    label: str  # 문서에 적힌 이름
    state: State
    amount: Found


class WeddingQuote(BaseModel):
    vendor: str | None
    money_unit: Unit
    package_price: Found
    vat: Literal["separate", "included", "unknown"]
    vat_quote: str | None  # 부가세를 판단한 문구
    items: list[WeddingItem]


schema = WeddingQuote
prompt = (
    "photo_files(원본·수정본 파일), dress_fitting(드레스 피팅비), early_start(이른 시간 추가비), "
    "helper(헬퍼·도우미비), album(앨범·액자 추가비)은 문서에 없어도 하나씩 만들고 not_mentioned로 둡니다. "
    "그 밖의 추가금은 other로 적고 label에 문서의 이름을 옮깁니다."
)

rows = [
    row("package_price", "패키지 기본가"),
    row("items", "추가 항목", "extras", names=ITEMS),
    row("vat", "부가세", "choice", choices=VAT_CHOICES),
]


class Options(BaseModel):
    skip: list[str] = Field(default_factory=list, max_length=50)  # 필요 없는 항목


options = [row("skip", "필요 없는 항목", "skip")]


def name_of(item: Any) -> str:
    return ITEMS.get(item.key, item.label)


def fill(values: dict[str, Any]) -> None:
    """정해진 다섯 항목 가운데 빠진 것을 '문서에 없음'으로 채운다."""
    have = {item["key"] for item in values["items"]}
    values["items"] += [
        {"key": key, "label": label, "state": "not_mentioned", "amount": Cell().model_dump()}
        for key, label in ITEMS.items()
        if key not in have
    ]


def trim(q: Any, opt: Options) -> Any:
    """필요 없다고 한 항목을 뺀 견적."""
    return q.model_copy(update={"items": [i for i in q.items if name_of(i) not in opt.skip]})


def total(q: Any, opt: Options) -> Total:
    t = Total()
    t.add("패키지 기본가", q.package_price, needed=True)
    for item in q.items:
        t.add(name_of(item), item.amount, needed=True)
    have = {item.key for item in q.items}
    t.unknown += [label for key, label in ITEMS.items() if key not in have and label not in opt.skip]
    if known(q.vat) == "separate":
        t.lines.append(("부가세 10%", won(t.known / 10)))
    elif q.vat.status == "missing":
        t.notes.append("부가세 표시가 없어 적힌 금액 그대로 더했습니다.")
    return t


def audit(q: Any) -> list[tuple[str, list[Cell]]]:
    return []


def questions(q: Any, opt: Options) -> list[str]:
    out, known_sum = [], total(q, opt).known
    if q.package_price.status == "missing":
        out.append("패키지 기본가는 부가세를 포함해 얼마입니까?")
    for item in q.items:
        name = name_of(item)
        if number(item.amount) is not None or item.amount.status != "missing":
            continue
        if item.state == "separate":
            out.append(f"{josa(name)} 별도라고 적혀 있습니다. 부가세를 포함해 얼마입니까?")
        else:
            out.append(f"{josa(name)} {known_sum:,}원에 들어 있습니까? 별도라면 부가세를 포함해 얼마입니까?")
    if q.vat.status == "missing":
        out.append(f"견적 금액 {known_sum:,}원은 부가세를 포함한 금액입니까?")
    return out
