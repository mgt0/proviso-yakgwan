"""환경 변수와 제한 값. 다른 파일은 설정을 여기서만 읽는다."""

import os
from pathlib import Path

ROOT = Path(__file__).parent


def _env(path: Path) -> None:
    """`.env`의 `이름=값` 줄을 환경 변수로 넣는다. 이미 있는 환경 변수가 먼저다."""
    if path.is_file():
        for line in path.read_text("utf-8-sig").splitlines():
            name, sep, value = line.partition("=")
            if sep and value.strip() and not name.lstrip().startswith("#"):
                os.environ.setdefault(name.strip(), value.strip().strip("\"'"))


_env(ROOT / ".env")  # API 키를 넣는 곳. 저장소에 올리지 않는다
DB = Path(os.environ.get("DB_PATH", ROOT / "proviso.db"))  # 계정과 기록. 저장소에 올리지 않는다
APP = ROOT.parent / "app" / "build" / "web"  # Flutter 웹 빌드. 있으면 /app/에서 연다
MODEL = os.environ.get("MODEL", "gemini-3.1-flash-lite")
FALLBACK_MODEL = os.environ.get("FALLBACK_MODEL", "gemini-3.5-flash-lite")  # MODEL이 붐빌 때
DAILY_LIMIT = int(os.environ.get("DAILY_LIMIT", "100"))  # 하루에 AI를 부르는 횟수
CLIENT_IP_HEADER = os.environ.get("CLIENT_IP_HEADER", "")  # 앞단이 보낸 사람 주소를 적는 머리말. 앞단이 있을 때만 켠다
# 공개한 앱의 주소(쉼표로 여럿). 적으면 그 주소의 화면에 답하고 계정 주소는 닫는다. 계정과 기록은 Firebase가 맡는다
APP_ORIGIN = [o.strip() for o in os.environ.get("APP_ORIGIN", "").split(",") if o.strip()]
PER_MINUTE = int(os.environ.get("PER_MINUTE", "30"))  # 한 사람이 1분에 파일을 보내는 횟수

MAX_FILES = 5
MAX_MB = 10
MAX_BYTES = MAX_MB * 1024 * 1024
MAX_PAGES = 10
MAX_PIXELS = 40_000_000  # 사진 한 장. 넘으면 펼치기 전에 거절
MAX_UNZIPPED = 50 * 1024 * 1024  # 엑셀 압축을 풀었을 때
MAX_TEXT = 60_000  # 붙여 넣은 글의 글자 수
MAX_CELLS = 5_000  # 엑셀에서 읽는 칸 수
MAX_JSON = 1024 * 1024  # compare, export 본문
AI_SECONDS = 90.0
