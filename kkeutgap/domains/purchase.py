"""업체 견적서: 부가세, 배송비, 설치비 조건을 맞춰 총액을 낸다."""

from itertools import product
from typing import Annotated, Any, Literal

from pydantic import BaseModel

from .common import VAT_CHOICES, Cell, Found, State, Total, Unit, Vat, josa, known, number, read_value, row, won

title = "업체 견적서"
hint = "품목, 수량, 단가와 부가세 표시가 보이는 쪽을 올려 주세요."
close = "보증 기간과 납기도 비교해 보세요."
caution = [
    "면세 품목이 섞인 견적은 부가세 10%를 그대로 곱할 수 없습니다. "
    "이때는 부가세를 '포함'으로 바꾸고 부가세 금액을 품목으로 추가해 주세요."
]


class Extra(BaseModel):
    """배송비, 설치비."""

    state: State
    amount: Found
    vat: Vat


class QuoteItem(BaseModel):
    name: str
    spec: str | None
    qty: Annotated[Found, "count"]
    unit_price: Found
    amount: Found  # 문서에 적힌 줄 합계. 검산에 쓴다


class PurchaseQuote(BaseModel):
    vendor: str | None
    money_unit: Unit
    items: list[QuoteItem]
    discount: Annotated[Found, "discount"]
    stated_total: Found  # 문서에 가장 크게 적힌 합계
    vat: Vat
    vat_quote: str | None  # 부가세를 판단한 문구
    shipping: Extra
    install: Extra
    valid_until: str | None
    payment_terms: str | None


schema = PurchaseQuote
prompt = (
    "품목 표의 줄마다 items를 하나씩 만듭니다. 소계, 부가세, 합계 줄은 items에 넣지 않습니다. "
    "품목 표가 없고 총액만 있으면 그 총액을 amount로 적은 품목 하나를 만듭니다. "
    "배송비와 설치비는 품목 표 안에 있어도 shipping과 install에만 적습니다. "
    "vat은 품목 단가에 부가세가 들어 있는지를 뜻합니다. "
    "공급가액과 세액이 나뉘어 적혀 있으면 separate입니다. "
    "shipping과 install의 vat은 그 금액 옆에 적힌 말로 고르고, "
    "문서 전체에 걸리는 부가세 표시가 있으면 그것을 따르고, 둘 다 없으면 unknown입니다."
)

rows = [
    row("vat", "부가세", "choice", choices=VAT_CHOICES),
    row("items", "품목", "items"),
    row("discount", "할인"),
    row("shipping", "배송비", "extra"),
    row("install", "설치비", "extra"),
    row("stated_total", "적힌 합계"),
    row("valid_until", "유효 기간", "text"),
    row("payment_terms", "결제 조건", "text"),
]


class Options(BaseModel):
    basis: Literal["with_vat", "without_vat"] = "with_vat"


options = [
    row("basis", "비교 기준", "choice", choices={"with_vat": "부가세 포함 총액", "without_vat": "부가세 뺀 금액"})
]


def _line(item: Any, read: Any) -> tuple[str, int] | None:
    """품목 한 줄의 이름과 금액. 수량이나 단가가 없으면 적힌 줄 합계를 쓴다."""
    qty, price, amount = read(item.qty), read(item.unit_price), read(item.amount)
    if qty is not None and price is not None:
        return f"{item.name} {qty:,} x {price:,}", won(qty * price)
    return None if amount is None else (item.name, won(amount))


def _extra(name: str, extra: Any, net: bool, t: Total) -> None:
    amount = number(extra.amount)
    if amount is None or (amount and extra.vat == "unknown"):
        t.unknown.append(name)
    elif amount and extra.vat == "separate" and not net:
        t.lines.append((f"{name}(부가세 10% 더함)", won(amount * 11 / 10)))
    elif amount and extra.vat == "included" and net:
        t.lines.append((f"{name}(부가세 뺌)", won(amount * 10 / 11)))
    elif amount:
        t.lines.append((name, won(amount)))


def _sum(q: Any, opt: Options, vat: str) -> Total:
    t, net = Total(), opt.basis == "without_vat"
    for item in q.items:
        line = _line(item, number)
        if line:
            t.lines.append(line)
        else:
            t.unknown.append(item.name)
    if not q.items:
        t.unknown.append("품목 금액")
    discount = number(q.discount)
    if discount and discount <= t.known:
        t.lines.append(("할인", -won(discount)))
    elif discount:
        t.unknown.append("할인")  # 품목 합계보다 큰 할인은 잘못 읽은 값으로 본다
    goods = t.known
    if vat == "separate" and not net:
        t.lines.append(("부가세 10%", won(goods / 10)))
    elif vat == "included" and net:
        t.lines.append(("부가세 빼기", won(goods * 10 / 11) - goods))
    _extra("배송비", q.shipping, net, t)
    _extra("설치비", q.install, net, t)
    return t


def total(q: Any, opt: Options) -> Total:
    vat = known(q.vat)
    if vat in ("separate", "included"):
        return _sum(q, opt, vat)
    t, other = _sum(q, opt, "included"), _sum(q, opt, "separate")
    t.cases.append(("부가세 포함 여부", f"부가세를 포함한 금액이면 {t.known:,}원, 별도이면 {other.known:,}원입니다."))
    return t


def _goods(q: Any) -> int | None:
    """검산에 쓰는 품목 합계. 확인 전 값도 쓴다."""
    lines = [_line(item, read_value) for item in q.items]
    if not lines or None in lines:
        return None
    return sum(line[1] for line in lines if line) - won(read_value(q.discount) or 0)


def _total_mismatch(q: Any) -> tuple[int, int] | None:
    """품목을 더한 값이 적힌 합계와 다르면 (계산값, 적힌 값)."""
    goods, stated = _goods(q), read_value(q.stated_total)
    if goods is None or stated is None:
        return None
    extras = [[0, x, won(x * 11 / 10)] for x in (read_value(q.shipping.amount) or 0, read_value(q.install.amount) or 0)]
    sums = [base + sum(add) for base in (goods, goods + round(goods / 10)) for add in product(*extras)]
    return None if any(abs(s - stated) <= len(q.items) for s in sums) else (goods, won(stated))


def audit(q: Any) -> list[tuple[str, list[Cell]]]:
    out: list[tuple[str, list[Cell]]] = []
    for item in q.items:
        qty, price, amount = (read_value(c) for c in (item.qty, item.unit_price, item.amount))
        if qty is None or price is None or amount is None:
            continue
        made = won(qty * price)
        if abs(made - amount) > 1 and abs(won(made * 11 / 10) - amount) > 1:
            out.append(
                (
                    f"{item.name}: 수량과 단가를 곱하면 {made:,}원인데 줄 합계는 {won(amount):,}원으로 적혀 있습니다.",
                    [item.qty, item.unit_price, item.amount],
                )
            )
    gap = _total_mismatch(q)
    if gap:
        out.append(
            (f"품목을 더하면 {gap[0]:,}원인데 견적서에는 {gap[1]:,}원으로 적혀 있습니다.", [q.stated_total, q.discount])
        )
    return out


def questions(q: Any, opt: Options) -> list[str]:
    out, t = [], total(q, opt)
    if q.vat.status == "missing":
        stated = number(q.stated_total)
        out.append(f"견적 금액 {won(stated) if stated else t.known:,}원은 부가세를 포함한 금액입니까?")
    out += [
        f"{item.name}의 금액이 적혀 있지 않습니다. 부가세를 포함해 얼마입니까?"
        for item in q.items
        if _line(item, read_value) is None
    ]
    for name, extra in (("배송비", q.shipping), ("설치비", q.install)):
        amount = number(extra.amount)
        if amount and extra.vat == "unknown":
            out.append(f"{name} {won(amount):,}원은 부가세를 포함한 금액입니까?")
        elif amount is None and extra.amount.status == "missing" and extra.state == "separate":
            out.append(f"{josa(name)} 별도라고 적혀 있습니다. 부가세를 포함해 얼마입니까?")
        elif amount is None and extra.amount.status == "missing":
            out.append(f"{josa(name)} {t.known:,}원에 들어 있습니까? 별도라면 부가세를 포함해 얼마입니까?")
    gap = _total_mismatch(q)
    if gap:
        out.append(f"품목을 더하면 {gap[0]:,}원인데 견적서에는 {gap[1]:,}원으로 적혀 있습니다. 어느 쪽이 맞습니까?")
    if not q.valid_until:
        out.append("이 견적은 언제까지 유효합니까?")
    return out
