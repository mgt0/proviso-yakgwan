# 프로비소 (Proviso)

청년이 약관을 쉬운 말로 읽고, 필요한 보장 종류를 추리고, 견적서를 쓰고, 계약 비용을 비교하는 휴대폰용 앱입니다. 보험사나 상품을 추천하지 않고 법률 판단을 하지 않습니다. 이 폴더는 파이썬 서버이고(폴더 이름은 옛 이름), 화면은 저장소의 `app/`(Flutter)입니다. 기획과 계산 규칙은 [계획서.md](../계획서.md)에 있습니다.

## 켜기

Python 3.11이 필요합니다. `kkeutgap` 폴더에서 한 번 설치합니다.

```
python -m pip install -r requirements.txt
```

그다음부터는 저장소 맨 위의 `start.cmd`를 두 번 누르면 서버가 켜지고 앱이 열립니다(8020번). 직접 켤 때는 `kkeutgap` 폴더에서 `python -m uvicorn app:app --port 8020 --no-access-log`를 실행합니다.

앱 화면은 저장소의 `app` 폴더에서 한 번 빌드해야 나옵니다. Flutter 3.50.4로 확인했습니다. PowerShell에서 실행합니다.

```
flutter build web --base-href /app/ --no-web-resources-cdn
```

브라우저에서 `http://localhost:8020/app/`을 엽니다. 예시 약관, 예시 견적서, 보험 혜택 찾기, 비용 비교 예시는 인터넷과 API 키 없이 됩니다. `http://localhost:8020`은 비교만 되는 옛 화면(`static/`)입니다. 화면은 2024년 이후의 Chrome, Edge, Safari 17.4 이상에서 열립니다.

올린 문서를 AI로 읽으려면 API 키가 필요합니다. 저장소 맨 위에서 `.\start.cmd keys`를 실행해 묻는 대로 붙여 넣습니다. 이 폴더의 `.env.example`을 `.env`로 복사해 적어도 됩니다. 환경 변수로 넣어도 되고, 둘 다 있으면 환경 변수를 씁니다. `.env`는 저장소에 올라가지 않습니다. 키가 실제로 통하는지는 앱의 설정 → 연결 상태에서 봅니다.

| 환경 변수 | 뜻 | 없으면 |
|---|---|---|
| `GEMINI_API_KEY` | Google Gemini API 키 | 약관 풀이, 문서 읽기, AI 코치가 꺼집니다. 예시와 직접 입력은 됩니다 |
| `MOUSER_API_KEY` | 전자 부품 검색(Mouser) 키 | 전자 부품을 LCSC에서만 찾습니다 |
| `ELEVENST_API_KEY` | 물품 검색(11번가) 키. 180일마다 다시 받습니다 | 물품을 직접 적습니다 |
| `DB_PATH` | 계정과 기록을 두는 SQLite 파일 | 이 폴더의 `proviso.db` |
| `MODEL` | 쓸 모델 | `gemini-3.1-flash-lite` |
| `FALLBACK_MODEL` | 앞의 모델이 붐빌 때 한 번 더 물을 모델 | `gemini-3.5-flash-lite` |
| `DAILY_LIMIT` | 하루에 AI를 부르는 횟수 | 100 |
| `PER_MINUTE` | 한 사람이 1분에 파일을 보내는 횟수 | 30 |
| `APP_ORIGIN` | 공개한 앱의 주소(쉼표로 여럿). 적으면 그 주소의 화면에 답하고 계정 주소를 닫습니다 | 이 서버가 화면과 계정을 모두 맡습니다 |
| `CLIENT_IP_HEADER` | 앞단 서버가 접속자 주소를 적는 머리말. 앞단이 있을 때만 적습니다 | 직접 접속한 주소로 셉니다 |

무료 Gemini 키로 보낸 내용은 Google이 제품 개선에 쓰고 사람이 읽을 수 있으며, 개인정보나 비밀을 보내지 말라고 약관에 적혀 있습니다. 만 18세 이상만 쓸 수 있습니다. 실제 문서를 받는 서비스로 공개하기 전에 유료로 바꾸고 동의 문구를 고쳐야 합니다. 출처: https://ai.google.dev/gemini-api/terms

부품·물품 찾기에서 앱 안에 가격까지 나오는 곳은 LCSC(키 없음), Mouser, 11번가(키 필요)입니다. 나머지 쇼핑몰은 `app/lib/shops.dart`에 있는 검색 주소를 열어 줍니다.

## Firebase와 Render 배포

화면·로그인·기록은 Firebase, 이 폴더의 서버는 Render 무료에 둡니다. 명령은 저장소 맨 위에서 실행합니다. 이름 `proviso-yakgwan`이 이미 쓰이고 있으면 `.firebaserc`, `app/live.json`, `firebase.json`, `render.yaml`을 함께 바꿉니다.

1. `npx -y firebase-tools@16.0.1 login --interactive`(일반 명령 창에서). Firebase가 처음인 계정은 2번이 403으로 멈춥니다. 그때는 https://console.firebase.google.com → 프로젝트 설정하여 시작하기 → 왼쪽 아래 "Google Cloud 프로젝트에 Firebase 추가"에서 만들어진 프로젝트를 고르고 약관에 동의합니다(애널리틱스는 끔)
2. `npx -y firebase-tools@16.0.1 projects:create proviso-yakgwan`
3. `npx -y firebase-tools@16.0.1 apps:create web proviso` 다음 `npx -y firebase-tools@16.0.1 apps:sdkconfig WEB`. 나온 `apiKey`를 `app/live.json`의 `FIREBASE_KEY`에 적습니다. 이 값은 앱에 실려 공개되는 값이고, 기록은 `firestore.rules`가 지킵니다.
4. `.\deploy.cmd`. 앱을 빌드해 `https://proviso-yakgwan.web.app`에 올리고 로그인 방법과 규칙을 적용합니다. 처음에는 Firestore를 `firebase.json`에 적힌 서울 리전에 만듭니다. Firestore API를 방금 켰다는 403이 나오면 1분 뒤 다시 실행합니다.
5. Render에서 New → Blueprint로 이 GitHub 저장소를 골라 `GEMINI_API_KEY`를 적습니다. 나중에 넣을 때는 서비스의 Environment에서 넣고 저장합니다. 자동 배포는 꺼 두었으니 코드를 바꾸면 Manual Deploy를 누릅니다.

Render 무료는 15분 동안 접속이 없으면 꺼지고, 다시 켜지는 데 1분쯤 걸리며, 그때 하루 횟수가 0이 됩니다. 로그인과 기록은 Firebase에 있어 그대로입니다. 시연하기 전에 한 번 열어 둡니다. Firebase 로그인 정보는 미국에, 기록은 서울(`asia-northeast3`)에 저장됩니다.

휴대폰의 "홈 화면에 추가"는 https 주소에서 됩니다.
저장소에 올리기 전에 API 키(`AQ.`, `AIza`, `sk-ant-`. `app/live.json`의 `FIREBASE_KEY`는 공개해도 되는 값)와 실제 문서가 들어 있지 않은지 찾아봅니다.

## 구조

| 자리 | 하는 일 |
|---|---|
| `app.py` | 모든 주소, 오류 문구, 횟수 제한 |
| `accounts.py` | 가입, 로그인, 로그아웃, 기록(내 컴퓨터에서 켤 때). 공개한 앱은 `app/lib/cloud.dart`가 Firebase를 씀 |
| `cover.py` | 상황에 맞는 보장 종류와 근거 |
| `parts.py` | 부품 검색. LCSC(키 없음), Mouser, 11번가와 환율 |
| `config.py` | `.env` 읽기 |
| `keys.py` | 키를 물어 `.env`에 적고 통하는지 확인 |
| `bom.py` | 부품표 엑셀 쓰기와 읽기. 구매 링크를 함께 넣음 |
| `pipeline/terms.py` | 약관 풀이와 AI 코치. 인용문을 원문과 대조 |
| `pipeline/policy.py` | 보험 증권에 적힌 보장을 옮겨 적고 원문과 대조 |
| `pipeline/read.py` `mask.py` | 파일을 글자와 그림으로 바꾸고 개인정보를 가림 |
| `pipeline/extract.py` | 가린 문서를 Gemini에 보내 값을 옮겨 적음 |
| `pipeline/check.py` | 옮긴 값을 원문과 대조하고 검산 |
| `domains/` | 분야마다 형식, 지시문, 총액 계산, 질문 |
| `compare.py` | 순위, 기준 금액, 싼 쪽이 바뀌는 달 |
| `export.py` | 엑셀 저장 |
| `static/` | 비교만 되는 옛 화면 |
| `samples/` | 비교 문서 20건, 약관 1건, 증권 1건과 정답. 회사와 사람은 모두 지어낸 것 |

올린 문서는 저장하지 않습니다. 로그인한 사람이 기록 저장을 켜 두면 풀이 결과만 저장합니다. AI에는 가린 문서만, 동의한 뒤에 보냅니다.

## 검사와 측정

```
python -m pip install -r requirements-dev.txt
..\verify.cmd
python samples/measure.py
```

앱의 환불 계산은 저장소의 `app` 폴더에서 확인합니다. 브라우저와 같은 자바스크립트로 바꿔 돌립니다.

```
dart compile js -o build/web_check.js tool/web_check.dart
node build/web_check.js
```

`verify.cmd`는 린트, 형식, 타입, 테스트, 화면 검사를 돌립니다. `measure.py`는 가상 문서 20건을 실제 AI에 읽혀 정확도와 비용을 재며 API 한도나 요금을 씁니다. 문서를 다시 만드는 `samples/make.py`는 Windows의 Edge를 씁니다.

## 알려진 한계

- 화면에 거꾸로(180도) 보이는 PDF는 담당자 이름이 자동으로 가려지지 않습니다. 손으로 칠해야 합니다.
- 사진과 스캔은 원문 대조를 할 수 없어 모든 값을 사람이 확인합니다.
- 전자 부품 재고는 공식 API가 아닌 공개 서비스(jlcsearch)에서 받아 몇 시간 늦을 수 있고 제조사 이름이 없습니다.
- 한 번에 파일 다섯 개, 파일마다 10MB와 10쪽까지 읽습니다. 한글(HWP) 파일은 PDF로 바꿔야 합니다.
