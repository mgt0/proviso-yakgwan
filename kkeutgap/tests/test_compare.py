"""순위, 기준 금액, 싼 쪽이 바뀌는 달. 계획서 13장의 표."""

import pytest
from compare import NothingToCompare, compare, drops, leaders, rank
from domains import DOMAINS
from domains.common import Total
from test_domains import DASOM, GAON, NARAE, RENT_A, RENT_B, SUBSCRIPTION, cell, make, purchase


def named(q, name):
    return q.model_copy(update={"vendor": name})


def run(name, *quotes, **opt):
    return compare(DOMAINS[name], list(quotes), DOMAINS[name].Options(**opt))


THREE = named(GAON, "가온가구"), named(NARAE, "나래가구"), named(DASOM, "다솜가구")


def test_three_furniture_quotes():
    r = run("purchase", *THREE)
    assert [(x["rank"], x["vendor"], x["diff"]) for x in r["ranked"]] == [(1, "나래가구", 0), (2, "가온가구", 70_000)]
    assert [(x["vendor"], x["wins_below"]) for x in r["waiting"]] == [("다솜가구", 150_000)]
    assert r["waiting"][0]["text"] == "설치비가 150,000원보다 싸면 1위가 됩니다."
    assert r["headline"] == "확인된 값으로는 나래가구가 가장 적습니다."


def test_filling_the_gap_changes_the_winner():
    dasom = named(purchase(170_000, 80_000, "included", 0, 120_000), "다솜가구")
    first = run("purchase", *THREE[:2], dasom)["ranked"][0]
    assert (first["vendor"], first["total"]) == ("다솜가구", 3_420_000)


def test_subscription_against_cash():
    r = run("subscription", named(make("subscription", **SUBSCRIPTION), "누리가전"))
    assert r["baselines"]["누리가전"]["flips"] == [45]
    assert r["drops"] == {"누리가전": [13, 25, 60]}
    assert "45개월째부터 일시불보다 많이 냅니다." in r["notes"]
    assert any("187,667원 적게" in note for note in r["notes"])
    assert r["headline"] is None


def test_rental_leader_changes_at_28():
    r = run("rental", named(RENT_A, "A"), named(RENT_B, "B"), months=27)
    assert r["flips"] == [28]
    assert r["ranked"][0]["vendor"] == "B"
    assert r["by_month"][27]["ranked"][0]["vendor"] == "A"


def test_different_terms_use_the_shorter_one():
    longer = make("subscription", **{**SUBSCRIPTION, "term": cell(48), "monthly": SUBSCRIPTION["monthly"]})
    r = run("subscription", named(make("subscription", **SUBSCRIPTION), "가"), named(longer, "나"))
    assert r["limit"] == 48
    assert len(r["by_month"]) == 48


def test_vendor_without_a_term_still_has_a_line():
    """약정을 모르는 업체도 그래프 자료에 있어야 화면이 멈추지 않는다."""
    unknown = make("subscription", **{**SUBSCRIPTION, "term": cell(None)})
    r = run("subscription", named(unknown, "가"), named(make("subscription", **SUBSCRIPTION), "나"))
    assert list(r["monthly"]) == r["vendors"]
    assert r["monthly"]["가"] == [None] * 60


def flat(amount, *unknown):
    return Total(lines=[("금액", amount)], unknown=list(unknown))


def test_same_total_same_rank():
    ranked, _ = rank({"가": flat(100), "나": flat(100), "다": flat(200)})
    assert [x["rank"] for x in ranked] == [1, 1, 3]


def test_everyone_waiting():
    ranked, waiting = rank({"가": flat(100, "설치비"), "나": flat(200, "배송비")})
    assert ranked == []
    assert [x["wins_below"] for x in waiting] == [None, None]


@pytest.mark.parametrize(
    ("known", "text"),
    [(300, "빠진 항목이 0원이어도 1위가 될 수 없습니다."), (200, "빠진 항목이 0원일 때만 1위와 같습니다.")],
)
def test_no_room_below_the_winner(known, text):
    _, waiting = rank({"가": flat(200), "나": flat(known, "설치비")})
    assert waiting[0]["text"] == text


def test_two_waiting_are_not_promised_first_place():
    _, waiting = rank({"가": flat(200), "나": flat(100, "설치비"), "다": flat(100, "배송비", "설치비")})
    assert waiting[0]["text"] == "설치비가 100원보다 싸면 가보다 쌉니다."
    assert waiting[1]["text"] == "배송비와 설치비를 더해 100원보다 싸면 가보다 쌉니다."


def test_unconfirmed_value_keeps_vendor_out_of_ranking():
    q = THREE[1].model_copy(deep=True)
    q.stated_total = cell(3_450_000)
    q.stated_total.status = "check"
    r = run("purchase", THREE[0], q)
    assert [x["vendor"] for x in r["ranked"]] == ["가온가구"]
    assert r["waiting"][0]["pending"] == 1


def test_empty_quotes_cannot_be_compared():
    with pytest.raises(NothingToCompare):
        run("purchase", make("purchase"))


def test_blank_and_repeated_vendor_names():
    assert run("purchase", GAON, named(NARAE, "가구"), named(NARAE, "가구"))["vendors"] == [
        "업체 1",
        "가구",
        "가구 (2)",
    ]


def test_leaders_and_drops():
    assert leaders({"가": [1, 2, 9], "나": [2, 2, 3]}) == [("가", 1, 2), ("나", 3, 3)]
    assert drops([10, 8, 9, 7]) == [2, 4]
