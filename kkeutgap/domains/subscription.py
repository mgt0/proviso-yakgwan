"""가전 구독: 몇 개월째에 해지하든 그때까지 내는 돈을 낸다."""

from typing import Annotated, Any, Literal

from pydantic import BaseModel, Field

from .common import (
    MAX_TERM,
    Band,
    Cell,
    Found,
    Total,
    Unit,
    at,
    joined,
    josa,
    months_of,
    number,
    read_value,
    row,
    spans,
    won,
)

title = "가전 구독"
hint = "월 요금이 적힌 계약서와 위약금 조항이 있는 쪽을 함께 올려 주세요."
close = "점검 주기와 무상 수리 기간도 비교해 보세요."
caution = [
    "중간에 해지하면 제품을 돌려주지만 일시불로 사면 제품이 남습니다. 두 금액은 같은 조건이 아닙니다.",
    "실제 약관은 날짜 단위로 계산하고 여기서는 개월 단위로 계산하므로 조금 다를 수 있습니다. "
    "'1년 이내'가 12개월째 말일을 포함하는지는 계약서 문구를 따릅니다.",
]


class Subscription(BaseModel):
    vendor: str | None
    product: str | None
    money_unit: Unit
    term: Annotated[Found, "months"]  # 약정 개월
    monthly: list[Band]  # 실제로 내는 월 요금
    list_monthly: Found  # 할인 전 월 요금. 위약금 계산의 기준
    upfront: Found  # 처음에 내는 돈
    register_fee: Found
    pickup_fee: Found  # 회수비
    benefit_refund: Found  # 해지하면 돌려줄 혜택
    penalty: Annotated[list[Band], "percent"]  # 위약금률(%)
    ownership: Literal["transfer", "return", "unknown"]  # 만기 뒤 내 것, 반납, 모름
    ownership_quote: str | None  # 소유권을 판단한 문구
    cash_price: Found  # 일시불 가격


schema = Subscription
prompt = (
    "monthly에는 실제로 내는 월 요금을 적고, 기간에 따라 다르면 구간을 나눕니다. "
    "요금이 하나면 1개월부터 약정 개월까지 한 구간입니다. "
    "list_monthly는 제휴카드나 결합 할인을 빼기 전 월 요금입니다. "
    "penalty에는 위약금률을 기간별로 적습니다. "
    '"1년 이내"는 1~12, "1년 경과 후 2년 이내"는 13~24입니다. '
    "마지막 구간의 to_month는 약정 개월입니다. "
    "ownership은 만기에 소유권이 넘어온다고 적혀 있으면 transfer, 반납이면 return, 말이 없으면 unknown입니다."
)

rows = [
    row("product", "제품", "text"),
    row("term", "약정 기간", "months"),
    row("monthly", "월 요금", "bands"),
    row("list_monthly", "할인 전 월 요금"),
    row("upfront", "초기 비용"),
    row("register_fee", "등록비"),
    row("pickup_fee", "회수비"),
    row("benefit_refund", "돌려줄 혜택"),
    row("penalty", "위약금률", "bands", unit="percent"),
    row("ownership", "만기 뒤", "choice", choices={"transfer": "내 것이 됨", "return": "반납"}),
    row("cash_price", "일시불 가격"),
]


class Options(BaseModel):
    months: int | None = Field(None, ge=1, le=MAX_TERM)
    care_monthly: int = Field(0, ge=0, le=10**8)


options = [row("care_monthly", "일시불로 살 때 예상 관리비(월)")]


def term(q: Any) -> int | None:
    return months_of(q.term)


def total(q: Any, opt: Options) -> Total:
    """opt.months개월째에 해지할 때 내는 돈. 약정 이상이면 만기까지 내는 돈."""
    t, n = Total(), term(q)
    if n is None:
        t.unknown.append("약정 기간")
        return t
    monthly = spans(q.monthly, n)
    if monthly is None:
        t.unknown.append("월 요금")
        return t
    m = min(opt.months or n, n)
    t.add("초기 비용", q.upfront, needed=False)
    for first, last, fee in monthly:
        count = min(last, m) - first + 1
        if count > 0:
            t.lines.append((f"월 요금 {fee:,} x {count}개월", won(fee * count)))
    if m == n:
        return t
    left, base, penalty = n - m, number(q.list_monthly), spans(q.penalty, n - 1, top=100)
    if base is None or penalty is None:
        t.unknown.append("위약금")
    else:
        rate = at(penalty, m)
        t.lines.append((f"위약금 {base:,} x {left}개월 x {rate:g}%", won(base * left * rate / 100)))
    register = number(q.register_fee)
    if register is None:
        t.unknown.append("등록비")
    elif register:
        t.lines.append((f"등록비 {register:,} x {left}/{n}", won(register * left / n)))
    t.add("회수비", q.pickup_fee, needed=True)
    t.add("돌려줄 혜택", q.benefit_refund, needed=False)
    return t


def baseline(q: Any, opt: Options, months: int) -> dict[str, Any] | None:
    """견줄 일시불 금액. 달마다 예상 관리비를 더한다."""
    cash = number(q.cash_price)
    if not cash:
        return None
    return {"label": "일시불", "values": [won(cash) + opt.care_monthly * m for m in range(1, months + 1)]}


def reason(q: Any, m: int) -> str | None:
    """m개월째 총액이 한 달 전보다 적은 까닭."""
    n = term(q)
    if m == n:
        return "만기를 채우면 위약금과 회수비를 내지 않기 때문입니다."
    penalty = spans(q.penalty, (n or 1) - 1, top=100)
    before, after = (at(penalty, m - 1), at(penalty, m)) if penalty else (0, 0)
    return f"위약금률이 {before:g}%에서 {after:g}%로 바뀌기 때문입니다." if before > after else None


def audit(q: Any) -> list[tuple[str, list[Cell]]]:
    out: list[tuple[str, list[Cell]]] = []
    n, fees, rates = read_value(q.term), [b.value for b in q.monthly], [b.value for b in q.penalty]
    if n and fees and not joined(q.monthly, int(n)):
        out.append(("월 요금 구간이 1개월부터 약정 끝까지 이어지지 않습니다.", fees))
    if n and rates and not joined(q.penalty, int(n) - 1):
        out.append(("위약금률 구간이 1개월부터 약정 끝까지 이어지지 않습니다.", rates))
    before, paid = read_value(q.list_monthly), [read_value(c) or 0 for c in fees]
    if before is not None and paid and before < max(paid):
        out.append(("할인 전 월 요금이 실제로 내는 월 요금보다 적게 읽혔습니다.", [q.list_monthly, *fees]))
    return out


def _ask(cell: Cell, name: str) -> str:
    return f"{josa(name, '을를')} 따로 냅니까? 낸다면 얼마입니까?" if cell.status == "missing" else ""


def questions(q: Any, opt: Options) -> list[str]:
    out = []
    if q.term.status == "missing":
        out.append("약정 기간은 몇 개월입니까?")
    if not q.monthly or any(b.value.status == "missing" for b in q.monthly):
        out.append("월 요금은 얼마입니까? 기간에 따라 달라집니까?")
    if not q.penalty or any(b.value.status == "missing" for b in q.penalty):
        out.append("약정 중에 해지하면 위약금을 어떻게 계산합니까? 기간별 비율을 알려 주시겠습니까?")
    if q.list_monthly.status == "missing":
        out.append("위약금은 할인 전 요금과 할인된 요금 가운데 무엇으로 계산합니까? 할인 전 월 요금은 얼마입니까?")
    fees = [_ask(q.register_fee, "해지할 때 등록비"), _ask(q.pickup_fee, "해지할 때 회수비")]
    out += [text for text in fees if text]
    if q.benefit_refund.status == "missing":
        out.append("해지하면 돌려줘야 하는 혜택이 있습니까? 있다면 얼마입니까?")
    if q.upfront.status == "missing":
        out.append("처음에 따로 내는 돈이 있습니까? 있다면 얼마입니까?")
    if q.ownership.status == "missing":
        out.append("약정이 끝나면 제품은 제 것이 됩니까, 반납합니까?")
    return out
