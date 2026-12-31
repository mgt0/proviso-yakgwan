"""업체끼리 견준다: 순위, 기준 금액, 싼 쪽이 바뀌는 달. 화면에 보일 문장도 여기서 만든다."""

from types import ModuleType
from typing import Any

from domains.common import Total, every_cell, josa

MAX_DROP_NOTES = 3


class NothingToCompare(Exception):
    pass


def join(names: list[str]) -> str:
    """['배송비', '설치비'] -> '배송비와 설치비'"""
    return names[0] if len(names) == 1 else f"{josa(', '.join(names[:-1]), '과와')} {names[-1]}"


def rank(totals: dict[str, Total]) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    """모르는 값이 없는 곳만 순위를 매기고, 나머지는 기준 금액을 낸다."""
    fixed = sorted((t.known, name) for name, t in totals.items() if t.fixed)
    best = fixed[0] if fixed else None
    ranked = [
        {
            "rank": 1 + sum(k < known for k, _ in fixed),
            "vendor": name,
            "total": known,
            "diff": known - fixed[0][0],
            "lines": totals[name].lines,
            "notes": totals[name].notes,
        }
        for known, name in fixed
    ]
    left = {name: t for name, t in totals.items() if not t.fixed}
    waiting = [
        {
            "vendor": name,
            "known": t.known,
            "unknown": t.unknown + [c for c, _ in t.cases],
            "pending": t.pending,
            "wins_below": best[0] - t.known if best and not t.cases and not t.pending else None,
            "text": _wait_text(t, best, alone=len(left) == 1),
            "lines": t.lines,
            "notes": t.notes,
        }
        for name, t in left.items()
    ]
    return ranked, waiting


def _wait_text(t: Total, best: tuple[int, str] | None, alone: bool) -> str:
    if t.pending:
        return f"확인하지 않은 값이 {t.pending}개 있어 순위에서 뺐습니다."
    if t.cases:
        more = [f"{josa(join(t.unknown), '은는')} 아직 몰라 더하지 않았습니다."] if t.unknown else []
        return " ".join([text for _, text in t.cases] + more)
    if best is None:
        return f"{josa(join(t.unknown), '을를')} 알아야 총액이 정해집니다."
    gap = best[0] - t.known
    if gap < 0:
        return "빠진 항목이 0원이어도 1위가 될 수 없습니다."
    if gap == 0:
        return "빠진 항목이 0원일 때만 1위와 같습니다."
    what = josa(t.unknown[0]) if len(t.unknown) == 1 else f"{josa(join(t.unknown), '을를')} 더해"
    return f"{what} {gap:,}원보다 싸면 {'1위가 됩니다' if alone else best[1] + '보다 쌉니다'}."


def leaders(series: dict[str, list[int]]) -> list[tuple[str, int, int]]:
    """가장 적게 내는 곳이 이어지는 구간: [(업체, 첫 달, 끝 달)]. 금액이 같으면 앞에 적힌 곳."""
    names = list(series)
    out: list[tuple[str, int, int]] = []
    for m, amounts in enumerate(zip(*series.values(), strict=False), 1):
        name = names[min(range(len(names)), key=lambda i: amounts[i])]
        if out and out[-1][0] == name:
            out[-1] = (name, out[-1][1], m)
        else:
            out.append((name, m, m))
    return out


def drops(a: list[int]) -> list[int]:
    """한 달 더 쓰면 오히려 적게 내는 달."""
    return [m for m in range(2, len(a) + 1) if a[m - 1] < a[m - 2]]


def _view(domain: ModuleType, totals: dict[str, Total]) -> dict[str, Any]:
    ranked, waiting = rank(totals)
    first = [r["vendor"] for r in ranked if r["rank"] == 1]
    headline, close = None, None
    if len(totals) > 1:
        if not ranked:
            headline = "아직 총액이 정해진 곳이 없습니다."
        elif len(ranked) == 1:
            headline = f"총액이 정해진 곳은 {first[0]} 하나입니다."
        elif len(first) > 1:
            headline = f"확인된 값으로는 {josa(join(first))} 똑같이 가장 적습니다."
        else:
            headline = f"확인된 값으로는 {josa(first[0])} 가장 적습니다."
    if len(ranked) > 1 and ranked[1]["diff"] * 100 < ranked[0]["total"]:  # 1%는 가정
        close = f"차이가 작습니다. {domain.close}"
    return {"headline": headline, "close": close, "ranked": ranked, "waiting": waiting}


def _leader_text(series: dict[str, list[int]], everyone: bool) -> tuple[str, list[int]]:
    parts = leaders(series)
    head = "" if everyone else "총액이 정해진 곳만 보면 "
    last_name, last_first, last_month = parts[-1]
    if len(parts) == 1:
        return f"{head}1개월부터 {last_month}개월까지 늘 {josa(last_name)} 가장 적게 냅니다.", []
    texts = [
        f"{last}개월까지는 {name}" if first == 1 else f"{first}개월부터 {last}개월까지는 {name}"
        for name, first, last in parts[:-1]
    ]
    return (
        f"{head}{', '.join(texts)}, {last_first}개월부터는 {josa(last_name)} 적게 냅니다.",
        [first for _, first, _ in parts[1:]],
    )


def _baseline_text(label: str, values: list[int], series: list[int]) -> tuple[list[str], list[int]]:
    parts = leaders({"base": values, "own": series})
    if len(parts) == 1:
        return [
            f"몇 개월째에 해지해도 {label}보다 많이 냅니다."
            if parts[0][0] == "base"
            else f"만기까지 써도 {label}보다 많이 내지 않습니다."
        ], []
    return (
        [
            f"{first}개월째부터 {label}보다 {'많이' if name == 'base' else '적게'} 냅니다."
            for name, first, _ in parts[1:]
        ],
        [first for _, first, _ in parts[1:]],
    )


def _drop_texts(domain: ModuleType, q: Any, series: list[int]) -> list[str]:
    biggest = sorted(sorted(drops(series), key=lambda m: series[m - 1] - series[m - 2])[:MAX_DROP_NOTES])
    out = []
    for m in biggest:
        less = series[m - 2] - series[m - 1]
        text = (
            f"{m - 1}개월째에 해지하는 것보다 {m}개월 만기를 채우면 {less:,}원 적게 냅니다."
            if m == len(series)
            else f"{m - 1}개월째보다 {m}개월째에 해지하면 {less:,}원 적게 냅니다."
        )
        out.append(" ".join(filter(None, [text, domain.reason(q, m)])))
    return out


def vendor_names(quotes: list[Any]) -> list[str]:
    """비었거나 겹치는 업체 이름을 구분되게 만든다."""
    out: list[str] = []
    for i, q in enumerate(quotes, 1):
        base = (q.vendor or "").strip() or f"업체 {i}"
        name, n = base, 2
        while name in out:
            name, n = f"{base} ({n})", n + 1
        out.append(name)
    return out


def _totals(domain: ModuleType, vendors: dict[str, Any], opt: Any) -> dict[str, Total]:
    out = {name: domain.total(q, opt) for name, q in vendors.items()}
    for name, t in out.items():
        t.pending = sum(c.status == "check" for c in every_cell(vendors[name]))
    return out


def _require(totals: dict[str, Total]) -> None:
    if not any(t.lines or t.pending for t in totals.values()):
        raise NothingToCompare


def _by_itself(domain: ModuleType, q: Any, opt: Any, n: int, series: list[int] | None) -> tuple[Any, list[str]]:
    """한 업체만 놓고 본 것: 견줄 일시불 금액과 안내 문장."""
    base = domain.baseline(q, opt, n) if hasattr(domain, "baseline") else None
    texts: list[str] = []
    if base:
        base["flips"] = []
    if base and series:
        texts, base["flips"] = _baseline_text(base["label"], base["values"], series)
    return base, texts + (_drop_texts(domain, q, series) if series else [])


def _over_time(domain: ModuleType, vendors: dict[str, Any], terms: dict[str, int], opt: Any) -> dict[str, Any]:
    """몇 개월째에 그만두든 볼 수 있게 달마다 견준다. 약정이 다르면 짧은 쪽까지만."""
    limit = min(terms.values())
    table = [_totals(domain, vendors, opt.model_copy(update={"months": m})) for m in range(1, max(terms.values()) + 1)]
    _require(table[limit - 1])
    monthly = {  # 약정을 모르는 업체도 빠뜨리지 않는다. 그래프와 표가 업체 이름으로 찾는다
        name: [t[name].known if name in terms and t[name].fixed else None for t in table[: terms.get(name, limit)]]
        for name in vendors
    }
    whole = {name: [v for v in values if v is not None] for name, values in monthly.items() if None not in values}
    notes: list[str] = []
    flips: list[int] = []
    if len(set(terms.values())) > 1:
        notes.append(f"약정 기간이 서로 달라 짧은 쪽인 {limit}개월까지만 견줍니다.")
    if len(whole) > 1:
        text, flips = _leader_text({k: v[:limit] for k, v in whole.items()}, len(whole) == len(vendors))
        notes.append(text)
    baselines = {}
    for name, n in terms.items():
        base, texts = _by_itself(domain, vendors[name], opt, n, whole.get(name))
        notes += [f"{name}: {text}" if len(vendors) > 1 else text for text in texts]
        if base:
            baselines[name] = base
    views = [_view(domain, t) for t in table[:limit]]
    months = min(opt.months or limit, limit)
    return {
        **views[months - 1],
        "months": months,
        "limit": limit,
        "by_month": views,
        "monthly": monthly,
        "baselines": baselines,
        "flips": flips,
        "drops": {k: drops(v) for k, v in whole.items()},
        "notes": notes,
    }


def compare(domain: ModuleType, quotes: list[Any], opt: Any) -> dict[str, Any]:
    if hasattr(domain, "trim"):
        quotes = [domain.trim(q, opt) for q in quotes]
    vendors = dict(zip(vendor_names(quotes), quotes, strict=True))
    terms = {name: n for name, q in vendors.items() if hasattr(domain, "term") and (n := domain.term(q))}
    result: dict[str, Any] = {
        "vendors": list(vendors),
        "months": None,
        "limit": None,
        "by_month": [],
        "monthly": {},
        "baselines": {},
        "flips": [],
        "drops": {},
        "notes": [],
        "caution": domain.caution,
        "questions": [
            {"vendor": name, "text": text} for name, q in vendors.items() for text in domain.questions(q, opt)
        ],
    }
    if terms:
        return {**result, **_over_time(domain, vendors, terms, opt)}
    now = _totals(domain, vendors, opt)
    _require(now)
    return {**result, **_view(domain, now)}
