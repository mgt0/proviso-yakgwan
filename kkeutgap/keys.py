r"""API 키를 물어 `.env`에 적고 실제로 통하는지 본다. 켜기: 저장소 맨 위의 .\start.cmd keys"""

import os
from getpass import getpass
from pathlib import Path

import parts
from config import ROOT
from pipeline import extract

ENV = ROOT / ".env"
ASK = {
    "GEMINI_API_KEY": ("Gemini", "약관 풀이, 증권, AI 코치", "https://aistudio.google.com/apikey"),
    "MOUSER_API_KEY": ("Mouser", "전자 부품", "https://www.mouser.com/api-hub/"),
    "ELEVENST_API_KEY": ("11번가", "물품 가격", "https://openapi.11st.co.kr/"),
}


def write(path: Path, new: dict[str, str]) -> None:
    """이름이 같은 줄만 바꾸고 나머지 줄은 그대로 둔다."""
    source = path if path.is_file() else ROOT / ".env.example"
    lines = source.read_text("utf-8-sig").splitlines()
    kept = [line for line in lines if line.partition("=")[0].strip() not in new]
    path.write_text("\n".join([*kept, *(f"{k}={v}" for k, v in new.items())]) + "\n", encoding="utf-8")


def main() -> None:
    print("키를 붙여 넣고 Enter를 누릅니다. 글자는 보이지 않습니다. 없으면 그냥 Enter를 누릅니다.\n")
    new = {}
    for name, (shop, use, url) in ASK.items():
        key = getpass(f"{shop} ({use})  발급: {url}\n키: ").strip()
        if key:
            new[name] = os.environ[name] = key
    write(ENV, new)
    states = {link["name"]: link["state"] for link in parts.links()}
    states["Gemini"] = "off" if not extract.ready() else "on" if extract.answers() else "bad"
    words = {"on": "연결됨", "off": "키 없음", "bad": "키가 틀렸거나 답이 없음"}
    print("\n" + "\n".join(f"{name}: {words[state]}" for name, state in states.items()))


if __name__ == "__main__":
    main()
