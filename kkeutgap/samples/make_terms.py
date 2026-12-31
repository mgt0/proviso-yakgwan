"""예시 약관 T1과 손으로 쓴 풀이를 만든다. 실행: kkeutgap 폴더에서 python samples/make_terms.py

업체와 약관은 모두 지어낸 것이다. 풀이는 AI가 내놓아야 하는 형식 그대로 적는다.
"""

import json
from typing import Any

from make import ANSWERS, CSS, DOCS, FAKE, f, facts
from playwright.sync_api import sync_playwright

# (번호, 제목, [항], 쪽)
ARTICLES: list[tuple[int, str, list[str], int]] = [
    (1, "목적", ["이 약관은 이음피트니스(이하 센터)의 시설 이용 조건을 정한다."], 1),
    (2, "회원", ["회원은 이용 신청서를 내고 이용료를 납부한 사람을 말한다."], 1),
    (3, "이용 시간", ["이용 시간은 평일 06시부터 23시, 주말 09시부터 18시까지로 한다."], 1),
    (4, "이용료", ["12개월 이용료는 660,000원으로 하며 등록할 때 모두 납부한다."], 1),
    (
        5,
        "계약 기간과 연장",
        [
            "계약 기간은 등록일부터 12개월로 한다.",
            "회원이 기간 만료 7일 전까지 해지 의사를 알리지 않으면 1개월씩 자동으로 연장된다.",
        ],
        1,
    ),
    (6, "회원 카드", ["회원 카드를 잃어버린 경우 재발급 비용은 5,000원으로 한다."], 1),
    (7, "이용 정지", ["회원은 계약 기간 안에 1회, 최대 30일까지 이용을 정지할 수 있다."], 1),
    (8, "운동복과 수건", ["운동복과 수건은 이용료에 포함한다."], 1),
    (
        9,
        "중도 해지",
        [
            "위약금은 이용료의 10%로 한다.",
            "회원이 중도 해지하는 경우 이용일수 1일당 10,000원을 공제한다.",
            "환불금은 해지일로부터 3영업일 안에 지급한다.",
        ],
        2,
    ),
    (10, "양도", ["회원권은 1회에 한하여 양도할 수 있으며 양도 수수료는 50,000원으로 한다."], 2),
    (11, "이용 제한", ["다른 회원에게 피해를 주는 경우 센터는 이용을 제한할 수 있다."], 2),
    (12, "휴관", ["센터는 매월 둘째 일요일과 명절 당일에 쉰다."], 2),
    (13, "귀중품", ["회원은 귀중품을 안내 데스크에 맡길 수 있다."], 2),
    (14, "사물함", ["계약이 끝난 뒤 7일이 지난 사물함의 물품은 센터가 폐기할 수 있다."], 2),
]
MARKS = "①②③"


def clause(
    n: int, k: int, topic: str, title: str, easy: str, ask: str | None = None, quote: str = ""
) -> dict[str, Any]:
    _, _, lines, page = ARTICLES[n - 1]
    mark = f"{MARKS[k - 1]} " if len(lines) > 1 else ""
    return {
        "title": title,
        "easy": easy,
        "topic": topic,
        "article": f"제{n}조 {k}항" if len(lines) > 1 else f"제{n}조",
        "quote": quote or mark + lines[k - 1],
        "page": page,
        "first": bool(ask),
        "ask": ask,
    }


CLAUSES = [
    clause(
        9,
        2,
        "해지",
        "중도 해지하면 하루에 10,000원씩 빠져요",
        "이용료를 12개월로 나눈 하루 값이 아니라, 다닌 날마다 10,000원을 빼요. 위약금 10%도 따로 빠져요.",
        "중도 해지하면 하루 10,000원씩 빼는 것이 맞나요? 월 이용료 기준으로 계산해 줄 수 있나요?",
    ),
    clause(
        5,
        2,
        "자동 연장",
        "끝나기 7일 전까지 말하지 않으면 한 달씩 연장돼요",
        "기간이 끝난다고 저절로 그만두는 계약이 아니에요. 그만두려면 7일 전까지 알려야 해요.",
        "연장되기 전에 문자로 알려 주나요? 연장된 달의 이용료는 얼마인가요?",
    ),
    clause(
        14,
        1,
        "보관",
        "끝나고 7일이 지나면 사물함 물건을 버려요",
        "계약이 끝난 뒤 7일이 지나면 사물함에 둔 물건을 센터가 버릴 수 있어요.",
        "버리기 전에 연락을 주나요?",
    ),
    clause(9, 1, "위약금", "그만두면 이용료의 10%를 내요", "이용료 660,000원의 10%라서 66,000원이에요."),
    clause(9, 3, "환불", "환불금은 3영업일 안에 줘요", "해지한 날부터 주말과 공휴일을 빼고 3일 안에 돌려줘요."),
    clause(
        10, 1, "양도", "한 번은 넘겨줄 수 있어요", "회원권을 다른 사람에게 한 번 넘길 수 있고, 수수료 50,000원을 내요."
    ),
    clause(
        7, 1, "이용 정지", "한 번, 30일까지 쉴 수 있어요", "계약 기간 안에 한 번만 쓸 수 있고 가장 길게는 30일이에요."
    ),
    clause(4, 1, "이용료", "660,000원을 등록할 때 다 내요", "12개월 이용료를 나누지 않고 한꺼번에 내요."),
    clause(6, 1, "카드", "카드를 잃어버리면 5,000원이에요", "회원 카드를 다시 받을 때 내는 돈이에요."),
    # 문장을 바꿔 옮긴 예. 원문에서 찾지 못해 "직접 확인"으로 나와야 한다
    clause(
        11,
        1,
        "이용 제한",
        "이용이 제한될 수 있어요",
        "다른 회원에게 피해를 주면 이용을 막을 수 있다고 해요.",
        quote="센터는 언제든지 회원의 이용을 제한할 수 있다.",
    ),
]


def step(label: str, amount: str) -> dict[str, str]:
    return {"label": label, "amount": amount}


# 예시 화면의 추천 질문과 답. clause는 CLAUSES의 순서(1부터)
COACH = [
    {
        "question": "30일 다니고 그만두면 얼마 받아요?",
        "known": True,
        "answer": "294,000원을 돌려받아요. 낸 돈에서 위약금과 30일 이용료를 뺀 금액이에요.",
        "steps": [step("낸 돈", "660,000원"), step("위약금 10%", "−66,000원"), step("30일 이용료", "−300,000원")],
        "clause": 1,
    },
    {
        "question": "언제까지 알려야 해요?",
        "known": True,
        "answer": "끝나기 7일 전까지 알려야 해요. 그때까지 말하지 않으면 한 달씩 연장돼요.",
        "steps": [],
        "clause": 2,
    },
    {
        "question": "친구에게 넘겨줄 수 있어요?",
        "known": True,
        "answer": "한 번은 넘겨줄 수 있어요. 수수료는 50,000원이에요.",
        "steps": [],
        "clause": 6,
    },
    {
        "question": "운동하다 다치면 치료비를 줘요?",
        "known": False,
        "answer": "이 약관에는 다쳤을 때 내용이 없어요. 센터에 보험을 들어 뒀는지 물어보세요.",
        "steps": [],
        "clause": None,
    },
]


def page(n: int) -> str:
    out = []
    for number, title, lines, where in ARTICLES:
        if where == n:
            body = [f"{MARKS[i]} {t}" for i, t in enumerate(lines)] if len(lines) > 1 else lines
            out.append(f"<h2>제{number}조 ({title})</h2>" + "".join(f"<p style='margin:2pt 0'>{t}</p>" for t in body))
    return "".join(out)


def main() -> None:
    head = facts([("업체", "이음피트니스"), ("상품", "12개월 회원권"), ("이용료", "660,000원")])
    html = f"<h1>회원 약관</h1>{head}{page(1)}<div style='break-before:page'></div>{page(2)}{FAKE}"
    with sync_playwright() as p:
        browser = p.chromium.launch(channel="msedge")
        sheet = browser.new_page()
        sheet.set_content(f"<style>{CSS}</style>{html}")
        (DOCS / "T1.pdf").write_bytes(sheet.pdf(prefer_css_page_size=True, print_background=True))
        browser.close()
    answer = {
        "company": "이음피트니스",
        "clauses": CLAUSES,
        "fee": f("660,000원", "12개월 이용료는 660,000원으로 하며", 1),
        "penalty": f("10%", "위약금은 이용료의 10%로 한다", 2),
        "daily": f("10,000원", "이용일수 1일당 10,000원을 공제한다", 2),
        "term": f("12개월", "계약 기간은 등록일부터 12개월로 한다", 1),
        "notice": f("7일", "기간 만료 7일 전까지 해지 의사를", 1),
    }
    text = json.dumps({"answer": answer, "coach": COACH}, ensure_ascii=False, indent=1)
    (ANSWERS / "T1.json").write_text(text + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
