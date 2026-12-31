"""웹 서버. 파일을 파이프라인에 넘기고 결과를 JSON으로 돌려준다. 계산도 저장도 여기서 하지 않는다."""

import base64
import datetime
import json
import logging
import threading
import time
from collections import Counter, deque
from functools import cache
from types import ModuleType
from typing import Annotated, Any, Literal

from fastapi import APIRouter, FastAPI, File, Form, Request, UploadFile
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, Response
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field, TypeAdapter, ValidationError
from starlette.exceptions import HTTPException

import accounts
import bom
import cover
import parts
from compare import NothingToCompare, compare
from config import (
    APP,
    APP_ORIGIN,
    CLIENT_IP_HEADER,
    DAILY_LIMIT,
    MAX_BYTES,
    MAX_FILES,
    MAX_JSON,
    MAX_MB,
    MAX_PAGES,
    PER_MINUTE,
    ROOT,
)
from domains import DOMAINS
from domains.common import blank, cells
from export import workbook
from pipeline import policy, terms
from pipeline.check import check
from pipeline.extract import ExtractError, answers, extract, ready
from pipeline.mask import Mask
from pipeline.read import FileError, Page, join, read

log = logging.getLogger("uvicorn.error")  # 문서 내용과 파일 이름은 적지 않는다
KST = datetime.timezone(datetime.timedelta(hours=9))
FILE_PATHS = ("/api/prepare", "/api/extract", "/api/terms", "/api/policy", "/api/bom/read")
JOIN_PATH = "/api/join"  # 사진 여러 장이라 더 크게 받고, 줄여서 묶는다
MAX_JOIN = 4 * MAX_BYTES
HEADERS = {
    "Content-Security-Policy": "default-src 'self'; img-src 'self' data:; object-src 'none'; base-uri 'none'; "
    "form-action 'none'; frame-ancestors 'none'",
    "X-Content-Type-Options": "nosniff",
    "Referrer-Policy": "no-referrer",
}
# Flutter 웹은 캔버스 엔진(WebAssembly)과 직접 만든 스타일을 쓴다. /app/에서만 연다
APP_CSP = (
    "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; "
    "img-src 'self' data: blob:; connect-src 'self' blob: data:; worker-src 'self' blob:; object-src 'none'; "
    "base-uri 'self'; form-action 'none'; frame-ancestors 'none'"
)
XLSX = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
ERRORS = {
    "FILE_TYPE": (415, "PDF, JPG, PNG, XLSX만 읽을 수 있습니다. 한글 파일은 PDF로 저장해서 올려 주세요."),
    "FILE_TOO_LARGE": (413, f"파일이 {MAX_MB}MB를 넘습니다. 필요한 쪽만 저장해서 올려 주세요."),
    "TOO_MANY_PAGES": (422, f"{MAX_PAGES}쪽까지 읽을 수 있습니다. 금액과 위약금이 적힌 쪽만 골라 올려 주세요."),
    "PDF_LOCKED": (422, "암호가 걸린 PDF입니다. 암호를 풀어 다시 저장한 뒤 올려 주세요."),
    "PDF_BROKEN": (422, "파일을 열 수 없습니다. 원본을 다시 내려받아 올려 주세요."),
    "CONSENT_REQUIRED": (
        400,
        "외부 AI로 보내는 데 동의해야 자동으로 읽을 수 있습니다. 동의하지 않으면 직접 입력할 수 있습니다.",
    ),
    "AI_BUSY": (503, '지금 요청이 많습니다. 잠시 뒤 "다시 읽기"를 눌러 주세요.'),
    "AI_TIMEOUT": (504, "읽는 데 시간이 너무 걸려 멈췄습니다. 쪽수를 줄이거나 다시 시도해 주세요."),
    "AI_OUTPUT": (502, "이 문서를 자동으로 읽지 못했습니다. 문서를 보면서 직접 입력해 주세요."),
    "AI_OFF": (503, "지금은 자동으로 읽을 수 없습니다. 직접 입력은 그대로 쓸 수 있습니다."),
    "DAILY_LIMIT": (429, "오늘 쓸 수 있는 자동 읽기 횟수를 다 썼습니다. 직접 입력은 그대로 쓸 수 있습니다."),
    "TOO_FAST": (429, "요청이 너무 잦습니다. 1분 뒤에 다시 시도해 주세요."),
    "NOTHING_TO_COMPARE": (422, "비교할 금액이 없습니다. 값을 하나 이상 확인하거나 입력해 주세요."),
    "BAD_REQUEST": (422, "보낸 값의 형식이 맞지 않습니다. 고친 값을 확인한 뒤 다시 시도해 주세요."),
    "LOGIN_REQUIRED": (401, "로그인이 풀렸습니다. 다시 로그인해 주세요."),
    "LOGIN_WRONG": (401, "이메일이나 비밀번호가 맞지 않습니다."),
    "LOGIN_LOCKED": (429, "여러 번 틀려 잠시 막았습니다. 15분 뒤에 다시 시도해 주세요."),
    "EMAIL_BAD": (422, "이메일 주소를 다시 확인해 주세요."),
    "EMAIL_TAKEN": (409, "이미 가입한 이메일입니다. 로그인해 주세요."),
    "RECORDS_FULL": (409, f"기록은 {accounts.MAX_RECORDS}개까지 남길 수 있습니다. 안 쓰는 기록을 지워 주세요."),
    "RECORD_GONE": (404, "지워진 기록입니다."),
    "PARTS_OFF": (503, "지금은 부품을 찾을 수 없습니다. 품명과 단가를 직접 적어 주세요."),
    "PARTS_BUSY": (503, "부품 가격을 가져오지 못했습니다. 잠시 뒤 다시 찾아 주세요."),
    "BOM_UNKNOWN": (422, "품명과 수량 칸을 찾지 못했습니다. 첫 줄에 칸 이름이 있는지 확인해 주세요."),
    "NOT_FOUND": (404, "없는 주소입니다. 첫 화면에서 다시 시작해 주세요."),
    "SERVER": (500, "처리하는 중에 문제가 생겼습니다. 입력한 값은 그대로 있습니다. 다시 시도해 주세요."),
}
# "예시 문서로 해 보기"에서 여는 가상 문서
SAMPLES = {
    "purchase": {"P1": "가온가구_견적.pdf", "P2": "나래가구_견적.pdf", "P3": "다솜가구_견적.pdf"},
    "subscription": {"G1": "누리가전_구독계약서.pdf"},
    "wedding": {"W1": "가스튜디오_견적.pdf", "W2": "나스튜디오_견적.pdf"},
    "rental": {"R1": "가람렌트_견적.pdf", "R2": "나루렌트_견적.pdf"},
}
MASKS: TypeAdapter[list[Mask]] = TypeAdapter(Annotated[list[Mask], Field(max_length=500)])

app = FastAPI(title="Proviso", docs_url=None, redoc_url=None, openapi_url=None)


# 오류: 모두 {"error": {code, message, field}} 한 가지 형식으로 보낸다


class Problem(Exception):
    def __init__(self, code: str, field: str | None = None):
        super().__init__(code)
        self.code, self.field = code, field


def failure(code: str, message: str | None = None, field: str | None = None) -> JSONResponse:
    status, text = ERRORS[code]
    return JSONResponse({"error": {"code": code, "message": message or text, "field": field}}, status)


@app.exception_handler(Problem)
@app.exception_handler(FileError)
@app.exception_handler(ExtractError)
@app.exception_handler(accounts.AccountError)
@app.exception_handler(parts.PartsError)
def _known_problem(request: Request, e: Any) -> JSONResponse:
    log.warning("%s %s", request.url.path, e.code)
    return failure(e.code, getattr(e, "message", None), getattr(e, "field", None))


@app.exception_handler(NothingToCompare)
def _nothing(request: Request, e: NothingToCompare) -> JSONResponse:
    return failure("NOTHING_TO_COMPARE")


@app.exception_handler(RequestValidationError)
@app.exception_handler(ValidationError)
def _bad_value(request: Request, e: Any) -> JSONResponse:
    return failure("BAD_REQUEST", field=".".join(map(str, e.errors()[0]["loc"])))


@app.exception_handler(HTTPException)
def _http(request: Request, e: HTTPException) -> JSONResponse:
    return failure("NOT_FOUND" if e.status_code in (404, 405) else "BAD_REQUEST")


@app.middleware("http")
async def guard(request: Request, call_next: Any) -> Response:
    """본문 크기를 먼저 막고, 보안 머리말을 붙이고, 뜻밖의 오류는 종류만 적는다."""
    path = request.url.path
    refused = _too_long(request) if request.method == "POST" else None
    try:
        response = refused or await call_next(request)
    except Exception as e:  # noqa: BLE001  오류 문장에 문서 내용이 섞일 수 있어 종류만 남긴다
        log.error("%s %s", path, type(e).__name__)
        response = failure("SERVER")
    response.headers.update(HEADERS)
    if path.startswith("/app/"):
        response.headers["Content-Security-Policy"] = APP_CSP
    response.headers["Cache-Control"] = "no-store" if path.startswith("/api/") else "no-cache"
    return response


# guard 바깥에 두어 guard가 막은 답도 앱이 읽게 한다
if APP_ORIGIN:
    app.add_middleware(
        CORSMiddleware, allow_origins=APP_ORIGIN, allow_methods=["GET", "POST"], allow_headers=["content-type"]
    )


def _too_long(request: Request) -> JSONResponse | None:
    length = request.headers.get("content-length", "")
    if not length.isdecimal():
        return failure("BAD_REQUEST")
    if request.url.path == JOIN_PATH:
        return failure("FILE_TOO_LARGE") if int(length) > MAX_JOIN else None
    if request.url.path in FILE_PATHS:
        return failure("FILE_TOO_LARGE") if int(length) > MAX_BYTES + MAX_JSON else None
    return failure("BAD_REQUEST", "보낸 내용이 너무 깁니다. 품목 수를 줄여 주세요.") if int(length) > MAX_JSON else None


# 사용 횟수. 1분 제한은 메모리에, 하루 횟수는 DB에 센다. 비용은 콘솔의 월 지출 상한이 마지막으로 막는다

_lock = threading.Lock()
_recent: deque[tuple[float, str]] = deque(maxlen=10_000)
# ponytail: 다시 켜면 0부터 센다. 전체 한도는 DB에 남으므로 비용은 넘지 않는다
_used: Counter[tuple[datetime.date, str]] = Counter()


def _who(request: Request) -> str:
    """보낸 사람의 주소. 보낸 사람이 지어낼 수 있는 X-Forwarded-For는 믿지 않는다."""
    forwarded = request.headers.get(CLIENT_IP_HEADER, "").strip() if CLIENT_IP_HEADER else ""
    return forwarded or (request.client.host if request.client else "")


def _slow_down(request: Request) -> None:
    """한 사람이 1분에 보내는 파일 수를 막는다."""
    who, now = _who(request), time.monotonic()
    with _lock:
        while _recent and _recent[0][0] < now - 60:
            _recent.popleft()
        if sum(w == who for _, w in _recent) >= PER_MINUTE:
            raise Problem("TOO_FAST")
        _recent.append((now, who))


def _spend(request: Request) -> None:
    """하루에 AI를 부르는 횟수를 센다. 한 사람이 절반 넘게 쓰지 못한다."""
    day = datetime.datetime.now(KST).date()
    me = (day, _who(request))
    with _lock:
        for old in [k for k in _used if k[0] != day]:
            del _used[old]
        if _used[me] >= (DAILY_LIMIT + 1) // 2 or not accounts.spend(day, DAILY_LIMIT):
            raise Problem("DAILY_LIMIT")
        _used[me] += 1


# 견적 비교


class Ask(BaseModel):
    domain: str
    options: dict[str, Any] = Field(default_factory=dict)
    quotes: list[Any] = Field(min_length=1, max_length=MAX_FILES)


def _domain(name: str) -> ModuleType:
    if name not in DOMAINS:
        raise Problem("BAD_REQUEST", "domain")
    return DOMAINS[name]


def _prepared(file_name: str, kind: str, pages: list[Page]) -> dict[str, Any]:
    return {
        "file_name": file_name,
        "kind": kind,
        "pages": [
            {
                "page": p.page,
                "width": p.width,
                "height": p.height,
                "has_text": p.has_text,
                "title": p.title,
                "rows": p.rows,
                "image": f"data:image/jpeg;base64,{base64.b64encode(p.jpeg).decode()}" if p.jpeg else None,
                "masks": p.found,
            }
            for p in pages
        ],
    }


@app.get("/api/health")
def health() -> dict[str, Any]:
    return {
        "ok": True,
        "ai": ready(),
        "parts": parts.ready(),
        "limits": {"files": MAX_FILES, "mb": MAX_MB, "pages": MAX_PAGES},
        "domains": {
            name: {
                "title": d.title,
                "hint": d.hint,
                "rows": d.rows,
                "options": d.options,
                "term": hasattr(d, "term"),
                "blank": _blank(d),
            }
            for name, d in DOMAINS.items()
        },
    }


def _blank(domain: ModuleType) -> dict[str, Any]:
    values = blank(domain.schema)
    if hasattr(domain, "fill"):
        domain.fill(values)
    return values


@app.post(JOIN_PATH)
def join_files(request: Request, file: Annotated[list[UploadFile], File(max_length=MAX_PAGES)]) -> Response:
    _slow_down(request)
    return Response(join([f.file.read() for f in file]), media_type="application/pdf")


@app.post("/api/prepare")
def prepare(request: Request, file: Annotated[UploadFile, File()]) -> dict[str, Any]:
    _slow_down(request)
    return _prepared(file.filename or "", *read(file.file.read()))


@app.post("/api/extract")
def extract_file(
    request: Request,
    file: Annotated[UploadFile, File()],
    domain: Annotated[str, Form()],
    masks: Annotated[str, Form()],
    consent: Annotated[bool, Form()] = False,
) -> dict[str, Any]:
    chosen, areas = _domain(domain), MASKS.validate_json(masks)
    if not consent:
        raise Problem("CONSENT_REQUIRED")
    if not ready():
        raise Problem("AI_OFF")
    _slow_down(request)
    _, pages = read(file.file.read(), areas)
    _spend(request)
    found, usage = extract(pages, chosen)
    log.info("/api/extract %s in=%s out=%s", domain, usage.input_tokens, usage.output_tokens)
    try:
        values, warnings = check(chosen, found, pages)
    except ValidationError as e:  # 옮겨 적은 값이 받을 수 있는 범위를 벗어남
        raise Problem("AI_OUTPUT") from e
    return {
        "domain": domain,
        "values": values,
        "warnings": warnings,
        "usage": {"input_tokens": usage.input_tokens, "output_tokens": usage.output_tokens},
    }


def _compared(ask: Ask) -> tuple[ModuleType, list[Any], Any, dict[str, Any]]:
    domain = _domain(ask.domain)
    quotes: list[Any] = TypeAdapter(list[cells(domain.schema)]).validate_python(ask.quotes)  # type: ignore[misc]
    opt = domain.Options.model_validate(ask.options)
    return domain, quotes, opt, compare(domain, quotes, opt)


@app.post("/api/compare")
def compare_quotes(ask: Ask) -> dict[str, Any]:
    return _compared(ask)[-1]


@app.post("/api/export")
def export_file(ask: Ask) -> Response:
    return Response(
        workbook(*_compared(ask)),
        headers={"Content-Disposition": 'attachment; filename="compare.xlsx"'},
        media_type=XLSX,
    )


@app.get("/api/sample/{domain}")
def sample(domain: str) -> dict[str, Any]:
    _domain(domain)
    return _sample(domain)


@cache
def _sample(name: str) -> dict[str, Any]:
    """저장해 둔 가상 문서와 정답. AI를 부르지 않는다."""
    files = []
    for doc, file_name in SAMPLES[name].items():
        kind, pages = read((ROOT / "samples" / "docs" / f"{doc}.pdf").read_bytes())
        answer = json.loads((ROOT / "samples" / "answers" / f"{doc}.json").read_text(encoding="utf-8"))["answer"]
        values, warnings = check(DOMAINS[name], DOMAINS[name].schema.model_validate(answer), pages)
        files.append({**_prepared(file_name, kind, pages), "values": values, "warnings": warnings})
    return {"domain": name, "files": files}


# 약관 풀이와 코치


@app.post("/api/terms")
def explain_terms(
    request: Request,
    file: Annotated[UploadFile, File()],
    masks: Annotated[str, Form()],
    consent: Annotated[bool, Form()] = False,
) -> dict[str, Any]:
    areas = MASKS.validate_json(masks)
    _may_ask(request, consent)
    _, pages = read(file.file.read(), areas)
    _spend(request)
    found, usage = terms.explain(pages)
    log.info("/api/terms in=%s out=%s", usage.input_tokens, usage.output_tokens)
    if not found["clauses"]:
        raise Problem("AI_OUTPUT")
    return {**found, "example": False}


@app.post("/api/policy")
def explain_policy(
    request: Request,
    file: Annotated[UploadFile, File()],
    masks: Annotated[str, Form()],
    consent: Annotated[bool, Form()] = False,
) -> dict[str, Any]:
    areas = MASKS.validate_json(masks)
    _may_ask(request, consent)
    _, pages = read(file.file.read(), areas)
    _spend(request)
    found, usage = policy.explain(pages)
    log.info("/api/policy in=%s out=%s", usage.input_tokens, usage.output_tokens)
    if not found["holds"]:
        raise Problem("AI_OUTPUT")
    return {**found, "example": False}


@app.get("/api/policy/sample")
@cache
def sample_policy() -> dict[str, Any]:
    """가상 증권과 손으로 옮긴 보장. 원문 대조는 실제와 똑같이 한다."""
    kind, pages = read((ROOT / "samples" / "docs" / "I1.pdf").read_bytes())
    saved = json.loads((ROOT / "samples" / "answers" / "I1.json").read_text(encoding="utf-8"))
    found = policy.check(policy.Policy.model_validate(saved["answer"]), pages)
    return {**found, "example": True, "file": _prepared("새봄손해보험_증권.pdf", kind, pages)}


def _may_ask(request: Request, consent: bool) -> None:
    if not consent:
        raise Problem("CONSENT_REQUIRED")
    if not ready():
        raise Problem("AI_OFF")
    _slow_down(request)


@app.get("/api/terms/sample")
@cache
def sample_terms() -> dict[str, Any]:
    """가상 약관과 손으로 쓴 풀이. 원문 대조는 실제와 똑같이 한다."""
    kind, pages = read((ROOT / "samples" / "docs" / "T1.pdf").read_bytes())
    saved = json.loads((ROOT / "samples" / "answers" / "T1.json").read_text(encoding="utf-8"))
    found = terms.check(terms.Terms.model_validate(saved["answer"]), pages)
    talk = [
        {"question": c["question"], **terms.answered(terms.Answer.model_validate(c), found["clauses"])}
        for c in saved["coach"]
    ]
    return {**found, "example": True, "coach": talk, "file": _prepared("이음피트니스_약관.pdf", kind, pages)}


class Said(BaseModel):
    role: Literal["user", "assistant"]
    text: str = Field(min_length=1, max_length=terms.MAX_SAID)


class Proof(BaseModel):
    article: str | None = Field(None, max_length=terms.MAX_ARTICLE)
    quote: str = Field(max_length=terms.MAX_SAID)
    page: int


class Question(BaseModel):
    clauses: list[Proof] = Field(min_length=1, max_length=120)
    talk: list[Said] = Field(min_length=1, max_length=20)
    consent: bool = False


@app.post("/api/coach")
def coach(request: Request, ask: Question) -> dict[str, Any]:
    if ask.talk[-1].role != "user" or ask.talk[0].role != "user":
        raise Problem("BAD_REQUEST", "talk")
    _may_ask(request, ask.consent)
    _spend(request)
    talk = [{"role": t.role, "text": terms.clean(t.text) if t.role == "user" else t.text} for t in ask.talk]
    answer, usage = terms.coach([c.model_dump() for c in ask.clauses], talk)
    log.info("/api/coach in=%s out=%s", usage.input_tokens, usage.output_tokens)
    return answer


@app.post("/api/cover")
def choose_cover(situation: cover.Situation) -> dict[str, Any]:
    return cover.choose(situation)


# 견적서의 부품


@app.post("/api/links")
def links(request: Request) -> list[dict[str, Any]]:
    """바깥 서비스를 실제로 한 번씩 불러 본 결과. on은 답함, off는 키 없음, bad는 키가 틀렸거나 답이 없음."""
    _slow_down(request)
    ai = answers() if ready() else None
    return [
        {
            "name": "Gemini",
            "use": "약관 풀이 · 증권 · AI 코치",
            "state": "off" if ai is None else "on" if ai else "bad",
        },
        *parts.links(),
    ]


class Search(BaseModel):
    shop: parts.Shop
    word: str = Field(min_length=2, max_length=80)


@app.post("/api/parts")
def find_parts(request: Request, search: Search) -> dict[str, Any]:
    _slow_down(request)
    return parts.search(search.word, search.shop)


@app.post("/api/bom")
def bom_file(sheet: bom.Sheet) -> Response:
    return Response(
        bom.workbook(sheet), headers={"Content-Disposition": 'attachment; filename="bom.xlsx"'}, media_type=XLSX
    )


@app.post("/api/bom/read")
def bom_read(request: Request, file: Annotated[UploadFile, File()]) -> dict[str, Any]:
    _slow_down(request)
    items, skipped = bom.parse(read(file.file.read())[1])
    if not items:
        raise Problem("BOM_UNKNOWN")
    return {"items": items, "skipped": skipped}


# 계정과 기록. 공개한 앱은 Firebase가 맡으므로(app/lib/cloud.dart) 열지 않는다

account = APIRouter()


class Entry(BaseModel):
    email: str = Field(max_length=254)
    password: str = Field(min_length=8, max_length=200)


class Password(BaseModel):
    password: str = Field(max_length=200)


class NewPassword(Password):
    new: str = Field(min_length=8, max_length=200)


class Login(Password):
    email: str = Field(max_length=254)


class Record(BaseModel):
    id: int | None = None
    kind: Literal["terms", "quote", "cover", "compare"]
    title: str = Field(min_length=1, max_length=100)
    body: dict[str, Any]


class RecordId(BaseModel):
    id: int


def _token(request: Request) -> str:
    kind, _, token = request.headers.get("authorization", "").partition(" ")
    return token if kind == "Bearer" else ""


@account.post("/api/signup")
def signup(request: Request, entry: Entry) -> dict[str, str]:
    _slow_down(request)
    return {"token": accounts.signup(entry.email, entry.password)}


@account.post("/api/login")
def login(request: Request, entry: Login) -> dict[str, str]:
    _slow_down(request)
    return {"token": accounts.login(entry.email, entry.password)}


@account.post("/api/logout")
def logout(request: Request) -> dict[str, bool]:
    accounts.logout(_token(request))
    return {"ok": True}


@account.get("/api/me")
def me(request: Request) -> dict[str, str]:
    return {"email": accounts.who(_token(request))[1]}


@account.post("/api/password")
def change_password(request: Request, entry: NewPassword) -> dict[str, str]:
    _slow_down(request)
    return {"token": accounts.change_password(_token(request), entry.password, entry.new)}


@account.post("/api/delete-account")
def delete_account(request: Request, entry: Password) -> dict[str, bool]:
    _slow_down(request)
    accounts.delete_account(_token(request), entry.password)
    return {"ok": True}


@account.get("/api/records")
def list_records(request: Request) -> list[dict[str, Any]]:
    return accounts.records(accounts.who(_token(request))[0])


@account.post("/api/records")
def save_record(request: Request, record: Record) -> dict[str, int]:
    user = accounts.who(_token(request))[0]
    if len(json.dumps(record.body)) > MAX_JSON // 4:
        raise Problem("BAD_REQUEST", "body")
    return {"id": accounts.save(user, record.kind, record.title, record.body, record.id)}


@account.post("/api/records/delete")
def forget_record(request: Request, record: RecordId) -> dict[str, bool]:
    accounts.forget(accounts.who(_token(request))[0], record.id)
    return {"ok": True}


if not APP_ORIGIN:
    app.include_router(account)
if APP.is_dir():
    app.mount("/app", StaticFiles(directory=APP, html=True))
app.mount("/", StaticFiles(directory=ROOT / "static", html=True))
