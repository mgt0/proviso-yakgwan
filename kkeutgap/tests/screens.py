"""서버를 잠깐 띄워 화면마다 ui-check를 돌린다. 실행: kkeutgap 폴더에서 python tests/screens.py"""

import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

CHECK = Path.home() / ".claude" / "hooks" / "ui-check.py"
PORT = 8765
HOME = f"http://127.0.0.1:{PORT}/"
DOMAINS = ("purchase", "subscription", "wedding", "rental")
STEPS = (2, 3, 4)


def wait(server: subprocess.Popen) -> None:
    for _ in range(100):
        if server.poll() is not None:
            break
        try:
            urllib.request.urlopen(HOME + "api/health", timeout=1).close()  # noqa: S310  내 서버 주소
            return
        except (urllib.error.URLError, TimeoutError):
            time.sleep(0.2)
    raise SystemExit("서버가 켜지지 않았습니다.")


def main() -> int:
    if not CHECK.exists():
        print(f"화면 검사를 건너뜀: {CHECK} 없음")
        return 0
    server = subprocess.Popen([sys.executable, "-m", "uvicorn", "app:app", "--port", str(PORT), "--log-level", "error"])
    try:
        wait(server)
        for name in DOMAINS:  # 첫 요청은 문서를 읽느라 느려 먼저 불러 둔다
            urllib.request.urlopen(f"{HOME}api/sample/{name}", timeout=60).close()  # noqa: S310  내 서버 주소
        pages = [HOME, *(f"{HOME}#sample-{name}-{step}" for name in DOMAINS for step in STEPS)]
        return subprocess.run([sys.executable, str(CHECK), *pages], check=False).returncode
    finally:
        server.terminate()


if __name__ == "__main__":
    sys.exit(main())
