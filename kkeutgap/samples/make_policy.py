"""예시 보험 증권 I1과 손으로 옮긴 보장을 만든다. 실행: kkeutgap 폴더에서 python samples/make_policy.py

보험사와 상품은 모두 지어낸 것이다.
"""

import json

from make import ANSWERS, CSS, DOCS, FAKE, facts
from playwright.sync_api import sync_playwright

# (보장 이름, 가입 금액, 내용, 보장 종류)
HOLDS = [
    ("상해사망", "1억원", "사고로 사망한 경우", None),
    ("골절진단비", "30만원", "골절로 진단받은 경우 1회", None),
    ("질병입원 실손의료비", "5,000만원", "입원 치료비 가운데 본인이 낸 금액", "medical"),
    ("질병통원 실손의료비", "20만원", "통원 1회당 본인이 낸 금액", "medical"),
    ("일상생활 배상책임", "1억원", "일상생활 중 남에게 입힌 손해", "liability"),
]


def main() -> None:
    head = facts(
        [
            ("보험사", "새봄손해보험"),
            ("상품", "새봄 종합보험"),
            ("계약자", "홍길동"),
            ("보험 기간", "2024-04-01 ~ 2044-04-01"),
        ]
    )
    rows = "".join(f"<tr><td>{n}</td><td>{a}</td><td>{t}</td></tr>" for n, a, t, _ in HOLDS)
    table = f"<table><tr><th>보장 이름</th><th>가입 금액</th><th>내용</th></tr>{rows}</table>"
    with sync_playwright() as p:
        browser = p.chromium.launch(channel="msedge")
        sheet = browser.new_page()
        sheet.set_content(f"<style>{CSS}</style><h1>보험 증권</h1>{head}{table}{FAKE}")
        (DOCS / "I1.pdf").write_bytes(sheet.pdf(prefer_css_page_size=True, print_background=True))
        browser.close()
    holds = [{"name": n, "amount": a, "key": k, "quote": f"{n} {a}", "page": 1} for n, a, _, k in HOLDS]
    answer = {"company": "새봄손해보험", "until": "2044-04-01", "holds": holds}
    (ANSWERS / "I1.json").write_text(
        json.dumps({"answer": answer}, ensure_ascii=False, indent=1) + "\n", encoding="utf-8"
    )


if __name__ == "__main__":
    main()
