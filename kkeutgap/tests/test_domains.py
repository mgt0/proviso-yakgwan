"""분야별 총액 계산. 계획서 12장의 값과 맞는지 본다."""

import pytest
from domains import DOMAINS
from domains.common import Cell, blank, cells, every_cell, josa


@pytest.mark.parametrize("name", DOMAINS)
def test_blank_values_are_all_missing(name):
    """직접 입력을 시작할 때 '원문에서 확인함'으로 보이는 칸이 있으면 안 된다."""
    schema = DOMAINS[name].schema
    found = every_cell(cells(schema)(**blank(schema)))
    assert found
    assert {c.status for c in found} == {"missing"}


# 계획서 12장의 표


def cell(value):
    return Cell(value=value, status="missing" if value is None else "user")


def bands(*parts):
    return [{"from_month": a, "to_month": b, "value": cell(v)} for a, b, v in parts]


def make(name, **values):
    """빈 견적에 아는 값만 채운다."""
    schema = DOMAINS[name].schema
    return cells(schema).model_validate({**blank(schema), **values})


def extra(amount, vat="included"):
    return {
        "state": "not_mentioned" if amount is None else "separate" if amount else "included",
        "amount": cell(amount),
        "vat": vat,
    }


def purchase(desk, chair, vat, shipping, install, **more):
    items = [
        {"name": n, "spec": None, "qty": cell(q), "unit_price": cell(p), "amount": cell(None)}
        for n, q, p in (("책상", 10, desk), ("의자", 20, chair))
    ]
    return make("purchase", items=items, vat=cell(vat), shipping=extra(shipping), install=extra(install), **more)


GAON = purchase(180_000, 65_000, "separate", 110_000, 0)
NARAE = purchase(185_000, 80_000, "included", 0, 0)
DASOM = purchase(170_000, 80_000, "included", 0, None)


def total(name, q, **opt):
    t = DOMAINS[name].total(q, DOMAINS[name].Options(**opt))
    assert t.known == sum(amount for _, amount in t.lines)
    return t


@pytest.mark.parametrize(
    ("q", "basis", "known", "unknown"),
    [
        (GAON, "with_vat", 3_520_000, []),
        (NARAE, "with_vat", 3_450_000, []),
        (DASOM, "with_vat", 3_300_000, ["설치비"]),
        (GAON, "without_vat", 3_200_000, []),
        (NARAE, "without_vat", 3_136_364, []),
    ],
)
def test_purchase(q, basis, known, unknown):
    t = total("purchase", q, basis=basis)
    assert (t.known, t.unknown) == (known, unknown)


def test_purchase_without_vat_mark_shows_both():
    t = total("purchase", purchase(180_000, 65_000, None, 0, 0))
    assert not t.fixed
    assert "3,100,000원" in t.cases[0][1]
    assert "3,410,000원" in t.cases[0][1]


def test_purchase_vat_applies_after_discount():
    assert total("purchase", purchase(180_000, 65_000, "separate", 0, 0, discount=cell(100_000))).known == 3_300_000


def test_purchase_extra_with_unknown_vat_is_unknown():
    q = purchase(185_000, 80_000, "included", 0, 0)
    q.shipping.amount, q.shipping.vat = cell(110_000), "unknown"
    assert total("purchase", q).unknown == ["배송비"]


def test_value_not_confirmed_is_not_added():
    """확인 전(check)인 금액은 0원으로도 그 값으로도 치지 않는다."""
    q = purchase(185_000, 80_000, "included", 110_000, 0)
    q.shipping.amount.status = "check"
    t = total("purchase", q)
    assert (t.known, t.unknown) == (3_450_000, ["배송비"])


SUBSCRIPTION = {
    "term": cell(60),
    "monthly": bands((1, 60, 39_000)),
    "list_monthly": cell(45_000),
    "register_fee": cell(100_000),
    "pickup_fee": cell(50_000),
    "penalty": bands((1, 12, 30), (13, 24, 20), (25, 60, 10)),
    "cash_price": cell(1_890_000),
}


@pytest.mark.parametrize(
    ("months", "known"),
    [
        (12, 1_246_000),
        (13, 1_058_333),
        (24, 1_370_000),
        (25, 1_240_833),
        (36, 1_602_000),
        (44, 1_864_667),
        (45, 1_897_500),
        (59, 2_357_167),
        (60, 2_340_000),
        (None, 2_340_000),
    ],
)
def test_subscription(months, known):
    t = total("subscription", make("subscription", **SUBSCRIPTION), months=months)
    assert (t.known, t.unknown) == (known, [])


def test_subscription_fee_changes_by_period():
    q = make("subscription", **{**SUBSCRIPTION, "monthly": bands((1, 12, 29_000), (13, 60, 39_000))})
    assert total("subscription", q).known == 12 * 29_000 + 48 * 39_000


def test_subscription_with_a_gap_is_unknown():
    q = make("subscription", **{**SUBSCRIPTION, "penalty": bands((1, 12, 30), (25, 60, 10))})
    assert total("subscription", q, months=12).unknown == ["위약금"]
    assert total("subscription", q, months=60).unknown == []


def rental(monthly, prepaid, **more):
    return make(
        "rental",
        **{
            "term": cell(48),
            "monthly": cell(monthly),
            "prepaid": cell(prepaid),
            "monthly_after_prepaid": cell("yes"),
            "penalty": bands((1, 48, 20)),
            **more,
        },
    )


RENT_A, RENT_B = rental(520_000, 0), rental(455_000, 3_600_000)


@pytest.mark.parametrize(
    ("months", "a", "b"),
    [
        (12, 9_984_000, 9_636_000),
        (24, 14_976_000, 14_904_000),
        (27, 16_224_000, 16_221_000),
        (28, 16_640_000, 16_660_000),
        (36, 19_968_000, 20_172_000),
        (48, 24_960_000, 25_440_000),
    ],
)
def test_rental(months, a, b):
    assert (total("rental", RENT_A, months=months).known, total("rental", RENT_B, months=months).known) == (a, b)


def test_rental_prepaid_not_yet_deducted():
    """빼기 전 금액이면 48개월 총액이 선납금만큼 적다. 어느 쪽인지 모르면 순위를 보류한다."""
    assert total("rental", rental(455_000, 3_600_000, monthly_after_prepaid=cell("no"))).known == 455_000 * 48
    t = total("rental", rental(455_000, 3_600_000, monthly_after_prepaid=cell(None)))
    assert [name for name, _ in t.cases] == ["선납금 공제 여부"]


def test_rental_over_distance():
    q = rental(520_000, 0, annual_km=cell(20_000), over_km_fee=cell(200))
    assert total("rental", q, km_per_year=22_500).known == 24_960_000 + 2_000_000
    assert total("rental", q).known == 24_960_000
    unlimited = rental(520_000, 0, annual_km=cell("무제한"))
    assert total("rental", unlimited, km_per_year=22_500).known == 24_960_000


def wedding(package, *amounts):
    keys = DOMAINS["wedding"].ITEMS
    items = [
        {"key": key, "label": label, "state": "not_mentioned" if amount is None else "separate", "amount": cell(amount)}
        for (key, label), amount in zip(keys.items(), amounts, strict=True)
    ]
    return make("wedding", package_price=cell(package), items=items, vat=cell("included"))


def test_wedding():
    a = total("wedding", wedding(2_900_000, 380_000, 50_000, 70_000, 250_000, 0))
    b = total("wedding", wedding(3_350_000, 0, 0, 0, None, 0))
    assert (a.known, a.unknown) == (3_650_000, [])
    assert (b.known, b.unknown) == (3_350_000, ["헬퍼비"])


@pytest.mark.parametrize(
    ("word", "pair", "want"),
    [
        ("설치비", "이가", "설치비가"),
        ("선납금", "이가", "선납금이"),
        ("위약금", "을를", "위약금을"),
        ("업체 2", "이가", "업체 2이(가)"),
    ],
)
def test_josa(word, pair, want):
    assert josa(word, pair) == want
