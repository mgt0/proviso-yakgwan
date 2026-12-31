"""가상 문서 20건을 실제 AI에 읽혀 계획서 18.2의 지표를 잰다. 무료 한도나 요금을 쓴다.

실행: kkeutgap 폴더에서 python samples/measure.py [문서 이름 ...]
환경 변수 GEMINI_API_KEY가 있어야 하고, MODEL을 바꾸면 다른 모델로 잰다.
"""

import json
import sys
import time
from pathlib import Path
from statistics import median
from typing import Any

HERE = Path(__file__).parent
sys.path.insert(0, str(HERE.parent))

from config import MODEL  # noqa: E402
from domains import DOMAINS  # noqa: E402
from pipeline.check import check  # noqa: E402
from pipeline.extract import ExtractError, extract, ready  # noqa: E402
from pipeline.mask import Mask  # noqa: E402
from pipeline.read import read  # noqa: E402

SCANS = ("G5", "W5")


def flat(node: Any, path: str = "") -> dict[str, dict[str, Any]]:
    """값마다 이름을 붙여 한 줄로 편다. 목록은 순서가 아니라 항목 이름이나 기간으로 짝을 짓는다."""
    if isinstance(node, list):
        out: dict[str, dict[str, Any]] = {}
        for i, x in enumerate(node):
            name: int | str = i
            if isinstance(x, dict) and "from_month" in x:
                name = f"{x['from_month']}~{x['to_month']}"
            elif isinstance(x, dict) and x.get("key", "other") != "other":
                name = x["key"]
            out |= flat(x, f"{path}[{name}]")
        return out
    if not isinstance(node, dict):
        return {}
    if "status" in node:
        return {path: node}
    return {k: v for name, x in node.items() for k, v in flat(x, f"{path}.{name}" if path else name).items()}


def score(want: dict[str, Any], got: dict[str, Any]) -> dict[str, list[str]]:
    """정답과 비교한 결과. wrong은 '원문에서 확인함'으로 보였는데 틀린 것이라 하나도 없어야 한다."""
    a, b = flat(want), flat(got)
    out: dict[str, list[str]] = {"all": [], "same": [], "missed": [], "wrong": []}
    for path in a | b:
        right, answer = (side.get(path, {}).get("value") for side in (a, b))
        if right is not None:
            out["all"].append(path)
        if right is not None and answer in (right, None):
            out["missed" if answer is None else "same"].append(path)
        if answer is not None and answer != right and b[path]["status"] == "matched":
            out["wrong"].append(f"{path}: 정답 {right}, 읽은 값 {answer}")
    return out


def main() -> int:
    if not ready():
        print("GEMINI_API_KEY가 없어 잴 수 없습니다.")
        return 1
    names = sys.argv[1:] or sorted(
        p.stem for p in (HERE / "answers").glob("[PGWR]*.json")
    )  # 약관 T1과 증권 I1은 형식이 다르다
    sums = {"글자": [0, 0], "사진·스캔": [0, 0]}
    seconds, tokens, wrong, missed, failed = [], [0, 0], 0, 0, 0
    for name in names:
        saved = json.loads((HERE / "answers" / f"{name}.json").read_text(encoding="utf-8"))
        domain = DOMAINS[saved["domain"]]
        data = next((HERE / "docs").glob(f"{name}.*")).read_bytes()
        start = time.perf_counter()
        masks = [Mask(page=p.page, box=m.get("box"), cell=m.get("cell")) for p in read(data)[1] for m in p.found]
        _, pages = read(data, masks)
        try:
            found, usage = extract(pages, domain)
        except ExtractError as e:
            failed += 1
            print(f"{name}: 실패 {e.code}")
            continue
        got, _ = check(domain, found, pages)
        seconds.append(time.perf_counter() - start)
        want, _ = check(domain, domain.schema.model_validate(saved["answer"]), pages)
        s = score(want, got)
        kind = sums["사진·스캔" if name in SCANS else "글자"]
        kind[0] += len(s["same"])
        kind[1] += len(s["all"])
        tokens = [tokens[0] + usage.input_tokens, tokens[1] + usage.output_tokens]
        wrong, missed = wrong + len(s["wrong"]), missed + len(s["missed"])
        print(
            f"{name}: 일치 {len(s['same'])}/{len(s['all'])}, 놓침 {len(s['missed'])}, 표시 없이 틀림 {len(s['wrong'])}"
        )
        for line in s["wrong"]:
            print(f"    {line}")
    print(f"\n모델 {MODEL}, 문서 {len(names)}건, 실패 {failed}건")
    print(f"표시 없이 틀린 값 {wrong}개, 놓친 값 {missed}개")
    print(", ".join(f"{kind} 일치 {same}/{count}" for kind, (same, count) in sums.items()))
    if seconds:
        print(f"처리 시간 중간값 {median(seconds):.1f}초, 토큰 입력 {tokens[0]:,} 출력 {tokens[1]:,}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
