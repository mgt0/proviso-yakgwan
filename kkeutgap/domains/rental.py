"""장기렌트: 선납금, 해지 수수료, 초과 주행까지 더해 기간별 총액을 낸다."""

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
    known,
    months_of,
    number,
    read_value,
    row,
    spans,
    won,
)

title = "장기렌트"
hint = "월 렌트료, 선납금, 약정 주행거리와 중도해지 조항이 보이는 쪽을 올려 주세요."
close = "보험 조건과 정비 포함 여부도 비교해 보세요."
caution = [
    "해지 수수료는 선납금을 뺀 월 렌트료로 계산했습니다. 약정서의 기준이 다르면 금액이 달라집니다.",
    "실제 약정은 날짜 단위로 계산하고 여기서는 개월 단위로 계산하므로 조금 다를 수 있습니다.",
]

UNLIMITED = "무제한"


class CarRental(BaseModel):
    vendor: str | None
    car: str | None  # 차종과 등급
    money_unit: Unit
    term: Annotated[Found, "months"]
    monthly: Found  # 표에 적힌 월 렌트료
    prepaid: Found  # 선납금
    deposit: Found  # 보증금
    monthly_after_prepaid: Literal["yes", "no", "unknown"]  # 적힌 월 렌트료가 선납금을 뺀 금액인가
    monthly_after_prepaid_quote: str | None  # 그렇게 판단한 문구
    annual_km: Annotated[Found, "km"]  # 1년 약정 주행거리. 제한이 없으면 raw는 "무제한"
    over_km_fee: Found  # 초과 1km당 금액
    penalty: Annotated[list[Band], "percent"]  # 해지 수수료율(%)
    buyout: Found  # 만기에 살 때 가격
    includes: list[str]  # 보험, 정비처럼 월 렌트료에 든 것


schema = CarRental
prompt = (
    "monthly는 표에 적힌 월 렌트료입니다. 선납금을 뺀 금액이라고 적혀 있으면 monthly_after_prepaid를 yes, "
    "빼기 전이라고 적혀 있으면 no, 말이 없으면 unknown으로 둡니다. "
    '주행거리에 제한이 없으면 annual_km의 raw에 문서의 말 그대로 "무제한"을 적습니다. '
    "penalty에는 중도해지 수수료율을 기간별로 적고, 비율이 하나면 1개월부터 약정 개월까지 한 구간입니다. "
    "buyout에는 만기에 살 수 있는 가격이라고 적힌 금액만 옮깁니다."
)

rows = [
    row("car", "차종", "text"),
    row("term", "약정 기간", "months"),
    row("monthly", "월 렌트료"),
    row("prepaid", "선납금"),
    row(
        "monthly_after_prepaid", "월 렌트료는", "choice", choices={"yes": "선납금을 뺀 금액", "no": "선납금을 빼기 전"}
    ),
    row("deposit", "보증금"),
    row("annual_km", "1년 약정 거리", "km"),
    row("over_km_fee", "초과 1km당"),
    row("penalty", "해지 수수료율", "bands", unit="percent"),
    row("buyout", "만기 인수가"),
    row("includes", "포함된 것", "list"),
]


class Options(BaseModel):
    months: int | None = Field(None, ge=1, le=MAX_TERM)
    km_per_year: int | None = Field(None, ge=0, le=1_000_000)


options = [row("km_per_year", "1년에 탈 거리", "km")]


def term(q: Any) -> int | None:
    return months_of(q.term)


def _sum(q: Any, opt: Options, n: int, monthly: float, deducted: bool) -> Total:
    """deducted가 False이면 적힌 월 렌트료에서 선납금 몫을 빼고 계산한다."""
    t, m = Total(), min(opt.months or n, n)
    left, prepaid = n - m, number(q.prepaid)
    t.add("선납금", q.prepaid, needed=True)
    rent = monthly * n - (0 if deducted else prepaid or 0)  # 약정 전체의 월 렌트료 합
    if rent < 0:
        t.unknown.append("월 렌트료")
        return t
    t.lines.append((f"월 렌트료 {won(rent / n):,} x {m}개월", won(rent * m / n)))
    if opt.km_per_year is not None and known(q.annual_km) != UNLIMITED:
        limit, fee = number(q.annual_km), number(q.over_km_fee)
        over = None if limit is None else max(0.0, (opt.km_per_year - limit) * m / 12)
        if over is None or (over and fee is None):
            t.unknown.append("초과 주행료")
        elif over and fee:
            t.lines.append((f"초과 주행 {won(over):,}km x {fee:,}", won(over * fee)))
    if left:
        penalty = spans(q.penalty, n - 1, top=100)
        if penalty is None:
            t.unknown.append("해지 수수료")
        else:
            rate = at(penalty, m)
            t.lines.append((f"해지 수수료 남은 렌트료의 {rate:g}%", won(rent * left / n * rate / 100)))
        if prepaid:
            t.lines.append(("돌려받는 선납금", -won(prepaid * left / n)))
    return t


def total(q: Any, opt: Options) -> Total:
    """opt.months개월째에 해지할 때 내는 돈. 약정 이상이면 만기까지 내는 돈."""
    n, monthly = term(q), number(q.monthly)
    if n is None or monthly is None:
        return Total(unknown=[name for name, v in (("약정 기간", n), ("월 렌트료", monthly)) if v is None])
    after = known(q.monthly_after_prepaid)
    if after == "no":
        t = _sum(q, opt, n, monthly, deducted=False)
    else:
        t = _sum(q, opt, n, monthly, deducted=True)
        if number(q.prepaid) and after != "yes":
            other = _sum(q, opt, n, monthly, deducted=False)
            t.cases.append(
                (
                    "선납금 공제 여부",
                    f"월 렌트료가 선납금을 뺀 금액이면 {t.known:,}원, 빼기 전 금액이면 {other.known:,}원입니다.",
                )
            )
    deposit, buyout = number(q.deposit), number(q.buyout)
    if deposit:
        t.notes.append(f"보증금 {won(deposit):,}원은 나중에 돌려받는 돈이라 총액에 넣지 않았습니다.")
    if buyout:
        t.notes.append(f"만기에 차를 사려면 {won(buyout):,}원이 따로 듭니다. 취득세 같은 비용은 별도입니다.")
    return t


def reason(q: Any, m: int) -> str | None:
    """m개월째 총액이 한 달 전보다 적은 까닭."""
    n = term(q)
    if m == n:
        return "만기를 채우면 해지 수수료를 내지 않기 때문입니다."
    penalty = spans(q.penalty, (n or 1) - 1, top=100)
    before, after = (at(penalty, m - 1), at(penalty, m)) if penalty else (0, 0)
    return f"해지 수수료율이 {before:g}%에서 {after:g}%로 바뀌기 때문입니다." if before > after else None


def audit(q: Any) -> list[tuple[str, list[Cell]]]:
    out: list[tuple[str, list[Cell]]] = []
    n, monthly, prepaid = read_value(q.term), read_value(q.monthly), read_value(q.prepaid)
    if n and q.penalty and not joined(q.penalty, int(n) - 1):
        out.append(("해지 수수료율 구간이 1개월부터 약정 끝까지 이어지지 않습니다.", [b.value for b in q.penalty]))
    if n and monthly and prepaid and prepaid > monthly * n:
        out.append(("선납금이 약정 전체의 월 렌트료보다 크게 읽혔습니다.", [q.prepaid, q.monthly]))
    return out


def questions(q: Any, opt: Options) -> list[str]:
    out = []
    monthly, prepaid = number(q.monthly), number(q.prepaid)
    if q.term.status == "missing":
        out.append("약정 기간은 몇 개월입니까?")
    if q.monthly.status == "missing":
        out.append("월 렌트료는 부가세를 포함해 얼마입니까?")
    if q.prepaid.status == "missing":
        out.append("선납금이 있습니까? 있다면 얼마이고, 월 렌트료는 선납금을 뺀 금액입니까?")
    elif monthly and prepaid and q.monthly_after_prepaid.status == "missing":
        out.append(f"월 렌트료 {won(monthly):,}원은 선납금을 뺀 금액입니까, 빼기 전 금액입니까?")
    if not q.penalty or any(b.value.status == "missing" for b in q.penalty):
        out.append("약정 중에 해지하면 위약금을 어떻게 계산합니까? 기간별 비율을 알려 주시겠습니까?")
    if q.annual_km.status == "missing":
        out.append("약정 주행거리는 1년에 몇 km입니까? 넘으면 1km에 얼마입니까?")
    elif q.over_km_fee.status == "missing" and known(q.annual_km) != UNLIMITED:
        out.append("약정 주행거리를 넘으면 1km에 얼마를 냅니까?")
    if q.deposit.status == "missing":
        out.append("보증금이 있습니까? 있다면 얼마이고 언제 돌려받습니까?")
    return out
