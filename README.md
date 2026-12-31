# 프로비소 (Proviso)

![server](https://img.shields.io/badge/server-FastAPI%20%2B%20Python%203.11-3776AB)
![app](https://img.shields.io/badge/app-Flutter%203.50-02569B)
![platform](https://img.shields.io/badge/platform-Web%20%7C%20Android%20%7C%20iOS-303841)

**사인하기 전에 약관을 쉬운 말로 풀어 주는 청년용 앱.** 약관을 조항마다 풀고, 상황에 맞는 보장 종류를 추리고, 견적서를 쓰고, 계약 비용을 끝까지 더해 비교합니다. 보험사나 상품을 추천하지 않고 법률 판단을 하지 않습니다.

[안드로이드 APK 다운로드](https://github.com/mgt0/proviso-yakgwan/releases/latest/download/proviso.apk) · [릴리스 안내](https://github.com/mgt0/proviso-yakgwan/releases/latest)

시험용 서명으로 만든 앱입니다. 예시 문서로 사용하고 개인정보가 담긴 문서는 올리지 마세요.

## 주요 기능

| 기능 | 내용 |
|---|---|
| 약관 풀이 | 사진·PDF·붙여 넣은 글을 조항마다 쉬운 말로. 인용문은 원문과 대조해 표시합니다 |
| 보험 혜택 찾기 | 사는 곳·일·상황을 고르면 먼저 볼 보험 보장 종류와 근거. 가진 보험 증권과 맞춰 봅니다 |
| 견적서 | 부품·물품 검색, 대표 양식 PDF, 구매 링크가 든 BOM 엑셀 |
| 비용 비교 | 업체 견적·가전 구독·스드메·장기렌트의 총액과 싼 쪽이 바뀌는 달 |
| AI 코치 | 읽은 약관을 두고 묻고 답하기 |

문서의 개인정보는 AI에 보내기 전에 가립니다. 모르는 값은 0원으로 치지 않고 묻습니다.

## 빠른 시작 (Windows)

저장소 맨 위에서 실행합니다. Python 3.11과 Flutter 3.50이 필요합니다.

```
python -m pip install -r kkeutgap/requirements.txt
cd app
flutter build web --base-href /app/ --no-web-resources-cdn
cd ..
.\start.cmd
```

예시 문서는 API 키 없이 됩니다. 키는 `.\start.cmd keys`로 넣고 `kkeutgap/.env`에만 저장됩니다(저장소에 올라가지 않음).

## 설정

값은 `kkeutgap/.env`에 둡니다. 양식은 `kkeutgap/.env.example`입니다.

| 이름 | 쓰는 곳 | 받는 곳 |
|---|---|---|
| `GEMINI_API_KEY` | 약관 풀이, 증권 읽기, 코치 | https://aistudio.google.com/apikey |
| `MOUSER_API_KEY` | 전자 부품 (없어도 LCSC에서 찾음) | https://www.mouser.com/api-hub/ |
| `ELEVENST_API_KEY` | 물품 가격 (없으면 쇼핑몰 링크만) | https://openapi.11st.co.kr/ |

`app/live.json`의 `FIREBASE_KEY`는 앱에 들어가는 공개용 식별값입니다. 기록은 `firestore.rules`가 본인에게만 엽니다.

## 구조

```
app/ (Flutter: 웹·안드로이드·아이폰) ─┬─ Firebase: 로그인, 기록, 웹 화면
                                      └─ kkeutgap/ (FastAPI) ─ Gemini, 부품·물품 검색, 엑셀
```

| 자리 | 내용 |
|---|---|
| `app/` | 앱 화면 |
| `kkeutgap/` | 파이썬 서버와 [설명](kkeutgap/README.md): 켜기, API 키, 서버 배포 |
| `계획서.md` | 처음 기획과 계산 규칙 |
| `verify.cmd` | 서버 린트·타입·테스트·화면 검사 |

## 휴대폰 앱 만들기

모두 `app` 폴더에서 실행합니다. `--dart-define-from-file=live.json`을 빼면 앱이 공개 서버 대신 `localhost`를 찾습니다. Windows에서는 폴더 경로에 한글이 있으면 빌드가 멈추므로 `C:\proviso`처럼 영문 경로에 내려받습니다. 스토어에 올릴 때마다 `pubspec.yaml`의 `version`에서 `+` 뒤 숫자를 올립니다.

### 안드로이드

```
flutter build apk --dart-define-from-file=live.json
flutter build appbundle --dart-define-from-file=live.json
```

앞의 것은 휴대폰에 바로 까는 `build/app/outputs/flutter-apk/app-release.apk`, 뒤의 것은 Google Play에 올리는 `build/app/outputs/bundle/release/app-release.aab`입니다. 서명 열쇠가 없으면 시험용으로 서명되어 스토어가 받지 않습니다. 열쇠는 한 번 만듭니다. `D:/keys`는 원하는 폴더로 바꿉니다.

```
keytool -genkey -v -keystore D:/keys/proviso-upload.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

`app/android/key.properties`에 적습니다. 이 파일과 열쇠는 저장소에 올라가지 않습니다. 열쇠와 비밀번호는 따로 보관합니다.

```
storePassword=비밀번호
keyPassword=비밀번호
keyAlias=upload
storeFile=D:/keys/proviso-upload.jks
```

### 아이폰

[iOS build](https://github.com/mgt0/proviso-yakgwan/actions/workflows/ios.yml)는 master에 앱이나 워크플로 변경이 올라오면 macOS에서 실행됩니다. GitHub에 로그인한 뒤 Run workflow로 직접 실행할 수도 있습니다. 성공한 작업의 Artifacts에서 14일 동안 내려받을 수 있습니다.

- `proviso-unsigned` 안의 IPA는 서명 전 파일입니다. 아이폰에 바로 설치하거나 TestFlight에 올릴 수 없습니다.
- `proviso-simulator` 안의 ZIP을 풀면 Mac의 iOS 시뮬레이터용 `Runner.app`이 나옵니다.

TestFlight용으로 서명하려면 Mac과 Xcode에서 다음 순서로 진행합니다(iOS 15 이상).

1. `open ios/Runner.xcworkspace` → Runner → Signing & Capabilities에서 Team을 고릅니다. 묶음 ID는 `kr.proviso.proviso`입니다.
2. `flutter build ipa --dart-define-from-file=live.json`
3. `build/ios/ipa`의 파일을 Transporter로 App Store Connect에 올리고 TestFlight에서 시험합니다.

### 스토어에 올리기 전에

- Google Play·Apple 개발자 계정(유료)
- 공개된 개인정보처리방침 주소
- 공개 서버에 `GEMINI_API_KEY` 넣기([순서](kkeutgap/README.md)). 키가 없으면 예시와 계산만 되고 AI로 문서 읽기와 코치는 되지 않습니다
- Gemini를 유료로 바꾸고 동의 문구 수정. 무료 키는 개인정보가 든 문서를 보낼 수 없습니다

## 알려진 제약

- 실제 휴대폰과 아이폰에서는 아직 확인하지 않았습니다. 안드로이드는 에뮬레이터에서 설치와 첫 화면을 확인했습니다.
- 화면에 거꾸로 보이는 PDF는 담당자 이름이 자동으로 가려지지 않아 손으로 칠해야 합니다.
- 전자 부품 자료(LCSC)는 비공식 공개 서비스라 재고가 늦을 수 있습니다.

## 테스트

저장소 맨 위에서 `.\verify.cmd`(서버 린트·타입·테스트·화면 검사), `app` 폴더에서 `flutter analyze`와 `flutter test`를 실행합니다.
