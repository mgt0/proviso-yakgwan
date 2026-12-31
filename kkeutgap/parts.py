"""부품과 물품 검색. 키는 서버에만 있고, 찾은 것마다 구매 링크를 함께 돌려준다.

전자 부품: JLCPCB·LCSC 재고(키 없음) https://docs.tscircuit.com/web-apis/jlcsearch-api
          공식 API가 아니라 공개 서비스라 재고가 몇 시간 늦을 수 있다.
          Mouser Search API  https://api.mouser.com/api/docs/V1
물품 구매: 11번가 상품검색 API  https://openapi.11st.co.kr/openapi/OpenApiGuide.tmall?commonCode=B001
환율: 유럽중앙은행 기준값 https://frankfurter.dev , 답이 없으면 https://www.exchangerate-api.com/docs/free
"""

import datetime
import json
import os
import re
import urllib.parse
import urllib.request
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from functools import lru_cache
from http.client import HTTPException
from typing import Any, Literal
from xml.etree import ElementTree

Shop = Literal["electronic", "goods"]
LCSC = "https://jlcsearch.tscircuit.com/components/list.json?"
MOUSER = "https://api.mouser.com/api/v1/search/keyword?"
ELEVEN = "https://openapi.11st.co.kr/openapi/OpenApiService.tmall?"
RATES = ("https://api.frankfurter.dev/v1/latest?base={}&symbols=KRW", "https://open.er-api.com/v6/latest/{}")
KEYS = {"electronic": "MOUSER_API_KEY", "goods": "ELEVENST_API_KEY"}
SECONDS = 10
RECORDS = 20
# LCSC와 Mouser는 영어 설명에서 찾는다. 앞에 있는 긴 말부터 바꾼다
ENGLISH = {
    "모터 드라이버": "motor driver", "모터드라이버": "motor driver", "전압 레귤레이터": "voltage regulator",
    "온도 센서": "temperature sensor", "온도센서": "temperature sensor", "가속도 센서": "accelerometer",
    "자이로 센서": "gyroscope", "연산 증폭기": "operational amplifier", "마이크로컨트롤러": "microcontroller",
    "레귤레이터": "voltage regulator", "트랜지스터": "transistor", "커패시터": "capacitor", "콘덴서": "capacitor",
    "인덕터": "inductor", "다이오드": "diode", "모스펫": "mosfet", "커넥터": "connector", "크리스탈": "crystal",
    "릴레이": "relay", "저항": "resistor", "퓨즈": "fuse", "부저": "buzzer", "버저": "buzzer", "옴": "ohm",
}  # fmt: skip


class PartsError(Exception):
    def __init__(self, code: str):
        super().__init__(code)
        self.code = code


def ready() -> dict[str, bool]:
    """전자 부품은 키가 없어도 LCSC에서 찾는다."""
    return {"electronic": True, "goods": bool(os.environ.get(KEYS["goods"]))}


def links() -> list[dict[str, str]]:
    """검색처마다 실제로 답하는지. 같은 날 두 번째부터는 받아 둔 답을 쓴다."""
    day = datetime.date.today()

    def state(name: str) -> str:
        key = {"Mouser": KEYS["electronic"], "11번가": KEYS["goods"]}.get(name)
        if key and not os.environ.get(key):
            return "off"
        try:
            _rate("USD", day) if name == "환율" else _search("lm358" if name != "11번가" else "멀티탭", name, day)
        except PartsError:
            return "bad"
        return "on"

    uses = {
        "LCSC": "전자 부품 재고와 단가",
        "Mouser": "전자 부품 재고와 단가",
        "11번가": "물품 가격",
        "환율": "달러 단가를 원화로",
    }
    with ThreadPoolExecutor(len(uses)) as pool:
        return [{"name": n, "use": uses[n], "state": s} for n, s in zip(uses, pool.map(state, uses), strict=True)]


def search(word: str, shop: Shop) -> dict[str, Any]:
    if not ready()[shop]:
        raise PartsError("PARTS_OFF")
    shops = ["11번가"] if shop == "goods" else ["LCSC", *(["Mouser"] if os.environ.get(KEYS["electronic"]) else [])]
    word, day = " ".join(word.split()).lower(), datetime.date.today()
    if shop == "electronic":
        for korean, english in ENGLISH.items():
            word = word.replace(korean, english)

    def ask(name: str) -> list[dict[str, Any]] | None:
        try:
            return _search(word, name, day)
        except PartsError:
            return None

    with ThreadPoolExecutor(len(shops)) as pool:
        answers = dict(zip(shops, pool.map(ask, shops), strict=True))
    got = {name: found for name, found in answers.items() if found is not None}
    if not got:
        raise PartsError("PARTS_BUSY")
    found = [p for parts in got.values() for p in parts]
    money = {b["currency"] for p in found for b in p["prices"]} - {"KRW", ""}
    rates = {m: rate for m in sorted(money) if (rate := _rate_or_none(m, day))}
    return {
        "source": " · ".join(got),
        "missing": [name for name in shops if name not in got],
        "day": day.isoformat(),
        "rates": rates,
        "parts": [{**p, "prices": [_in_won(b, rates) for b in p["prices"]]} for p in found],
    }


@lru_cache(maxsize=500)
def _search(word: str, name: str, day: datetime.date) -> list[dict[str, Any]]:
    """하루 횟수 제한이 있는 곳이 있어 같은 말은 하루에 한 번만 묻는다. 오류는 남기지 않는다."""
    try:
        if name == "LCSC":
            return _lcsc(word)
        ask: Callable[[str, str], list[dict[str, Any]]] = _mouser if name == "Mouser" else _eleven
        return ask(word, os.environ[KEYS["electronic" if name == "Mouser" else "goods"]])
    except (OSError, ValueError, KeyError, TypeError, AttributeError, ElementTree.ParseError, HTTPException):
        # 원래 오류에는 키가 든 주소가 있을 수 있어 이어 붙이지 않는다
        raise PartsError("PARTS_BUSY") from None


@lru_cache(maxsize=50)
def _rate(money: str, day: datetime.date) -> dict[str, Any]:
    """1 단위가 몇 원인지와 그 값의 날짜."""
    for url in RATES:
        try:
            data = json.loads(_get(url.format(money)))
            won = float(data["rates"]["KRW"])
            if won > 0:
                return {"won": won, "day": data.get("date") or data["time_last_update_utc"][5:16]}
        except (OSError, ValueError, KeyError, TypeError, HTTPException):
            continue
    raise PartsError("PARTS_BUSY")


def _rate_or_none(money: str, day: datetime.date) -> dict[str, Any] | None:
    try:
        return _rate(money, day) if re.fullmatch(r"[A-Z]{3}", money) else None
    except PartsError:
        return None


def _in_won(price: dict[str, Any], rates: dict[str, Any]) -> dict[str, Any]:
    """원화로 바꾸고 원래 값은 was에 남긴다. 환율이 없으면 그대로 둔다. 0원으로 만들지 않는다."""
    if price["currency"] not in rates:
        return price
    won = round(price["price"] * rates[price["currency"]]["won"], 2)
    if won <= 0:
        return price
    return {"qty": price["qty"], "price": won, "currency": "KRW", "was": {k: price[k] for k in ("price", "currency")}}


def _steps(text: Any) -> list[dict[str, Any]]:
    """ "1-99:0.055,100-:0.0435" 를 수량별 단가로 푼다. 읽지 못한 토막은 버린다."""
    found = re.findall(r"(?:^|,)\s*(\d+)-\d*:(\d+(?:\.\d+)?)(?=,|\s*$)", str(text or ""))
    prices = [{"qty": max(1, int(n)), "price": float(p), "currency": "USD"} for n, p in found if float(p) > 0]
    return sorted(prices, key=lambda b: b["qty"])


def _lcsc(word: str) -> list[dict[str, Any]]:
    query = urllib.parse.urlencode({"search": word, "limit": RECORDS, "full": "true"})
    rows = json.loads(_get(LCSC + query))["components"][:RECORDS]
    return [_lcsc_part(p) for p in rows if p.get("lcsc") and p.get("mfr")]


def _lcsc_part(p: dict[str, Any]) -> dict[str, Any]:
    prices = _steps(p.get("price"))
    return {
        "name": str(p.get("subcategory") or p.get("category") or p["mfr"]),
        "mpn": str(p["mfr"]),
        "maker": "",  # 응답에 제조사 이름이 없다
        "shop": "LCSC",
        "stock": _count(p.get("stock")),
        "least": prices[0]["qty"] if prices else 1,
        "step": 1,
        "prices": prices,
        "with_vat": False,
        "spec": str(p.get("package") or ""),
        "note": str(p.get("description") or ""),
        "link": f"https://www.lcsc.com/product-detail/C{int(p['lcsc'])}.html",
    }


def _get(url: str, body: bytes | None = None) -> bytes:
    headers = {
        "User-Agent": "proviso",
        **({"Content-Type": "application/json", "Accept": "application/json"} if body else {}),
    }
    request = urllib.request.Request(url, body, headers)  # noqa: S310  위에 적은 https 주소뿐이다
    with urllib.request.urlopen(request, timeout=SECONDS) as answer:  # noqa: S310
        return bytes(answer.read(5_000_000))


def _count(text: Any) -> int | None:
    digits = re.sub(r"\D", "", str(text or ""))
    return int(digits) if digits else None


def _link(text: Any) -> str | None:
    """https 주소만 쓴다. 11번가는 http로 적어 준다."""
    url = re.sub(r"^http://", "https://", str(text or "").strip())
    return url if url.startswith("https://") else None


def _mouser(word: str, key: str) -> list[dict[str, Any]]:
    body = {"SearchByKeywordRequest": {"keyword": word, "records": RECORDS, "startingRecord": 0, "searchOptions": ""}}
    data = json.loads(_get(MOUSER + urllib.parse.urlencode({"apiKey": key}), json.dumps(body).encode()))
    if data.get("Errors"):
        raise PartsError("PARTS_BUSY")
    return [_mouser_part(p) for p in (data.get("SearchResults") or {}).get("Parts") or []]


def _mouser_part(p: dict[str, Any]) -> dict[str, Any]:
    breaks = p.get("PriceBreaks") or []
    money = next((b["Currency"] for b in breaks if b.get("Currency")), "")  # 한 부품의 단가는 통화가 같다
    prices = [
        {"qty": b["Quantity"], "price": b["RawPrice"], "currency": b.get("Currency") or money}
        for b in breaks
        if b.get("Quantity") and b.get("RawPrice")
    ]
    return {
        "name": str(p.get("Description") or ""),
        "mpn": str(p.get("ManufacturerPartNumber") or ""),
        "maker": str(p.get("Manufacturer") or ""),
        "shop": "Mouser",
        "stock": _count(p.get("AvailabilityInStock")),
        "least": _count(p.get("Min")) or 1,
        "step": _count(p.get("Mult")) or 1,
        "prices": sorted(prices, key=lambda b: b["qty"]),
        "with_vat": False,
        "note": "",
        "link": _link(p.get("ProductDetailUrl")),
    }


def _eleven(word: str, key: str) -> list[dict[str, Any]]:
    query = {"key": key, "apiCode": "ProductSearch", "keyword": word, "pageNum": 1, "pageSize": RECORDS}
    text = _get(ELEVEN + urllib.parse.urlencode(query, encoding="cp949", errors="replace")).decode("cp949", "replace")
    text = re.sub(r"^\s*<\?xml[^>]*\?>", "", text)  # 표준 XML 도구는 EUC-KR을 읽지 못해 글자로 바꾼 뒤 넘긴다
    if "<!DOCTYPE" in text or "<!ENTITY" in text:
        raise PartsError("PARTS_BUSY")
    try:
        root = ElementTree.fromstring(text)  # noqa: S314  위에서 ENTITY를 거절했다
    except ElementTree.ParseError:  # 안내 문서의 예처럼 주소의 &를 그대로 적은 응답
        root = ElementTree.fromstring(re.sub(r"&(?!\w+;|#\d+;)", "&amp;", text))  # noqa: S314
    if root.tag == "ErrorResponse":
        raise PartsError("PARTS_BUSY")
    return [_eleven_part(p) for p in root.iter("Product")]


def _eleven_part(p: ElementTree.Element) -> dict[str, Any]:
    price = _count(p.findtext("ProductPrice"))
    delivery = " ".join((p.findtext("Delivery") or "").split())
    return {
        "name": re.sub(r"<[^>]*>", "", p.findtext("ProductName") or "").strip(),
        "mpn": "",
        "maker": "",
        "shop": f"11번가 {p.findtext('Seller') or ''}".strip(),
        "stock": None,
        "least": 1,
        "step": 1,
        "prices": [{"qty": 1, "price": price, "currency": "KRW"}] if price else [],
        "with_vat": True,  # 소비자 판매가. 견적서에 담을 때 부가세를 뺀다
        "note": f"배송 {delivery}" if delivery else "",
        "link": _link(p.findtext("DetailPageUrl") or p.findtext("ProductDetailUrl")),
    }
