"""상황 세 가지로 먼저 볼 보장 종류를 추린다. AI를 부르지 않고, 보험사 상품 이름을 말하지 않는다."""

from typing import Any, Literal

from pydantic import BaseModel, Field

Home = Literal["parents", "rent", "dorm", "own"]
Work = Literal["student", "employee", "freelance", "seeking"]
Extra = Literal["car", "delivery", "pet", "abroad"]


class Situation(BaseModel):
    home: Home
    work: Work
    extras: list[Extra] = Field(default_factory=list, max_length=4)


FSS_DAILY = "https://www.fss.or.kr/fsszine/20170910/finance05.jsp"
LAW_DELIVERY = "https://easylaw.go.kr/CSP/CnpClsMain.laf?popMenu=ov&csmSeq=1589&ccfNo=3&cciNo=1&cnpClsNo=2"
FSC_MEDICAL = "https://www.fsc.go.kr/no010101/79180"
FSS_TRAVEL = "https://www.fss.or.kr/fss/bbs/B0000188/view.do?nttId=193553&menuNo=200218"

# source가 None이면 공공기관 자료로 확인하지 못한 일반 설명이다. 화면에 그렇게 적는다.
COVERS: dict[str, dict[str, Any]] = {
    "delivery": {
        "name": "이륜차 보험, 배달용",
        "why": "가정용으로 가입하면 배달하다 난 사고는 보상받지 못할 수 있어요",
        "what": "돈을 받고 배달하는 동안 난 사고를 보상하는 이륜차 보험이에요. 유상운송용이라고 불러요.",
        "when": ["배달하다 다른 차나 사람과 부딪혔을 때", "배달 앱에서 보험 증명을 달라고 할 때"],
        "before": [
            "지금 보험의 용도가 가정용인지 유상운송용인지 보세요.",
            "의무보험은 용도와 관계없이 꼭 들어야 해요.",
        ],
        "source": LAW_DELIVERY,
    },
    "car": {
        "name": "자동차 보험",
        "why": "내 차가 있으면 의무이고, 빌려 타면 따로 확인해야 해요",
        "what": "운전하다 남에게 입힌 손해를 보상해요. 자동차를 가진 사람은 의무로 가입해요.",
        "when": ["내 차를 운전할 때", "부모님 차나 빌린 차를 운전할 때"],
        "before": [
            "부모님 차는 보험의 운전자 범위에 내가 들어 있는지 보세요.",
            "하루만 탄다면 하루짜리 보험이 있는지 물어보세요.",
        ],
        "source": LAW_DELIVERY,
    },
    "fire": {
        "name": "세입자 화재 배상",
        "why": "내 잘못으로 불이 나면 집주인에게 물어줘야 할 수 있어요",
        "what": "빌려 사는 집에 불을 냈을 때 집주인과 이웃의 손해를 물어주는 보장이에요.",
        "when": ["요리하다 불이 나 벽과 천장이 탔을 때", "불이 옆집으로 번졌을 때"],
        "before": [
            "관리비에 단체 화재보험이 들어 있는지 관리실에 물어보세요.",
            "건물 보험이 있어도 세입자 책임은 빠질 수 있어요.",
        ],
        "source": None,
    },
    "home": {
        "name": "주택 화재 보험",
        "why": "내 집이면 수리비도 내가 내요",
        "what": "불이 났을 때 집과 살림의 손해를 보상해요.",
        "when": ["불이 나 집을 고쳐야 할 때"],
        "before": ["아파트라면 단체 화재보험의 보장 금액을 먼저 확인하세요."],
        "source": None,
    },
    "liability": {
        "name": "일상생활 배상책임",
        "why": "가족 보험에 특약으로 들어 있을 수 있어요",
        "what": "일상에서 실수로 남에게 입힌 손해를 대신 물어주는 보장이에요.",
        "when": ["내가 사는 집에서 물이 새 아랫집이 젖었을 때", "실수로 남의 물건을 망가뜨렸을 때"],
        "before": [
            "내 보험과 가족 보험 증권에서 먼저 찾아보세요.",
            "두 개를 들어도 실제로 물어준 돈까지만 나눠서 받아요.",
        ],
        "source": FSS_DAILY,
    },
    "medical": {
        "name": "실손의료비",
        "why": "이미 있으면 하나 더 들어도 더 받지 못해요",
        "what": "병원비 가운데 내가 낸 돈의 일부를 돌려받는 보장이에요.",
        "when": ["다치거나 아파서 병원비를 냈을 때"],
        "before": [
            "크레딧포유(credit4u.or.kr)에서 가입한 실손보험을 볼 수 있어요.",
            "여러 개를 들어도 실제로 낸 병원비까지만 나눠서 받아요.",
        ],
        "source": FSC_MEDICAL,
    },
    "group": {
        "name": "회사 단체보험",
        "why": "회사가 단체 실손을 들어 뒀을 수 있어요",
        "what": "회사가 직원 앞으로 들어 둔 보험이에요. 개인 실손과 겹칠 수 있어요.",
        "when": ["개인 실손과 회사 실손을 함께 내고 있을 때"],
        "before": [
            "인사팀에 단체 실손이 있는지 물어보세요.",
            "겹치면 하나를 멈출 수 있어요. 보장 금액을 비교한 뒤에 정하세요.",
        ],
        "source": FSC_MEDICAL,
    },
    "pet": {
        "name": "반려동물 치료비와 배상",
        "why": "치료비와 물림 사고는 따로 보장해요",
        "what": "반려동물 치료비, 그리고 반려동물이 남을 다치게 했을 때 물어주는 보장이에요.",
        "when": ["수술이나 입원비가 많이 나왔을 때", "산책하다 남을 물었을 때"],
        "before": [
            "가입할 수 있는 나이와 빠지는 병을 먼저 보세요.",
            "물림 사고는 일상생활 배상책임으로 되는지 확인하세요.",
        ],
        "source": None,
    },
    "travel": {
        "name": "해외여행 보험",
        "why": "해외 병원비는 국내 실손으로 안 될 수 있어요",
        "what": "여행 중 다치거나 아플 때 드는 돈과 짐을 잃어버린 손해를 보상해요.",
        "when": ["여행하다 현지 병원에 갔을 때", "비행기가 늦어 밥값이나 숙소비를 썼을 때"],
        "before": [
            "국내 의료비 특약은 이미 실손이 있으면 겹쳐서 받지 못해요.",
            "비행기 지연은 직접 쓴 돈만 되는지 약관에서 보세요.",
        ],
        "source": FSS_TRAVEL,
    },
}


def choose(s: Situation) -> dict[str, Any]:
    """새로 챙길 것과 이미 있는지 먼저 볼 것."""
    fresh: list[str] = [k for k in ("delivery", "car") if k in s.extras]
    fresh += {"rent": ["fire"], "dorm": ["fire"], "own": ["home"], "parents": []}[s.home]
    fresh += [k for k, extra in (("pet", "pet"), ("travel", "abroad")) if extra in s.extras]
    have = ["liability", "medical"] + (["group"] if s.work == "employee" else [])
    return {"fresh": [{"key": k, **COVERS[k]} for k in fresh], "have": [{"key": k, **COVERS[k]} for k in have]}
