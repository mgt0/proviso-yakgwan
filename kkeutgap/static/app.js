// 상태, 단계 이동, 서버 호출. 화면 모듈끼리는 서로 부르지 않고 여기서 받은 ctx로만 일한다.
import { button, el, fill } from "./dom.js";
import { drawMask, masksOf, sentAs } from "./mask.js";
import { drawResult } from "./result.js";
import { drawReview, dismissReview } from "./review.js";

const $ = (id) => document.getElementById(id);
const SCREENS = { 2: drawMask, 3: drawReview, 4: drawResult };
const SLOW_MS = 20_000;

const state = { step: 1, domain: "purchase", sample: false, works: {}, count: 0 };
let health = null;
let sampleRequest = 0;

const ctx = {
  get health() { return health; },
  get rules() { return health.domains[state.domain]; },
  get sample() { return state.sample; },
  get domain() { return state.domain; },
  /** 분야마다, 예시와 내 문서를 따로 둔다. 예시를 열어도 내 문서가 지워지지 않는다. */
  get work() {
    const key = (state.sample ? "sample-" : "") + state.domain;
    return state.works[key] ??= { docs: [], options: {}, view: {}, same: new Map(), used: [], result: null, turn: 0 };
  },
  get docs() { return ctx.work.docs.filter((d) => d.values); },
  name(doc) { return doc.values?.vendor?.trim() || `업체 ${ctx.docs.indexOf(doc) + 1}`; },
  say(text) {
    clearTimeout(state.notice);
    const note = document.querySelector(".note");
    note.textContent = text;
    if (text) state.notice = setTimeout(() => { note.textContent = ""; }, 6500);
  },
  go, call, read, compare, byHand, newDoc,
  redraw(step) { if (state.step === step) SCREENS[step](ctx, $(`body-${step}`)); },
  openSample: (domain = state.domain) => openSample(domain, 2),
};

/* 서버 호출 */

async function call(path, body) {
  const json = body && !(body instanceof FormData);
  let response;
  try {
    response = await fetch(path, body && {
      method: "POST", body: json ? JSON.stringify(body) : body, headers: json ? { "Content-Type": "application/json" } : {},
    });
    if (response.ok) return await (path === "/api/export" ? response.blob() : response.json());
  } catch {
    throw new Error("인터넷 연결을 확인해 주세요. 입력한 값은 그대로 있습니다.");
  }
  const told = await response.json().catch(() => null);
  throw Object.assign(new Error(told?.error?.message ?? "서버가 답하지 않습니다. 잠시 뒤 다시 해 주세요."),
    { code: told?.error?.code });
}

function newDoc(more) {
  return { id: ++state.count, file: null, name: "", pages: [], masks: [], status: "", error: null, values: null, warnings: [], ...more };
}

function byHand(doc) {
  return Object.assign(doc, { values: structuredClone(ctx.rules.blank), warnings: [], error: null, status: "hand" });
}

/** 파일마다 따로 읽는다. 하나가 실패해도 나머지는 그대로 간다. */
async function read(docs) {
  const work = ctx.work;
  const shown = () => {
    if (ctx.work !== work) return;
    ctx.redraw(3);
  };
  await Promise.all(docs.map(async (doc) => {
    const form = new FormData();
    for (const [key, value] of Object.entries({
      file: doc.file, domain: state.domain, masks: sentAs(doc), consent: $("agree").checked })) form.append(key, value);
    Object.assign(doc, { status: "reading", error: null, values: null, warnings: [], sent: sentAs(doc), slow: false });
    const timer = setTimeout(() => { doc.slow = true; shown(); }, SLOW_MS);
    try {
      const told = await call("/api/extract", form);
      if (doc.status === "reading") Object.assign(doc, { status: "done", values: told.values, warnings: told.warnings });
    } catch (error) {
      if (doc.status === "reading") Object.assign(doc, { status: "failed", error: error.message, sent: null });
    }
    clearTimeout(timer);
    shown();
  }));
}

const filled = (value) => value !== null && typeof value === "object"
  && ("status" in value ? value.value !== null : Object.values(value).some(filled));

/** 값이 하나라도 있는 업체만 보낸다. 늦게 온 옛 답은 버리고 false를 준다. */
async function compare() {
  const work = ctx.work;
  const turn = ++work.turn;
  const some = ctx.docs.filter((d) => filled(d.values));
  const used = some.length ? some : ctx.docs;
  let result;
  try {
    result = await call("/api/compare", { domain: state.domain, options: work.options, quotes: used.map((d) => d.values) });
  } catch (error) {
    if (turn !== work.turn) return false;
    throw error;
  }
  if (turn !== work.turn) return false;
  Object.assign(work, { result, used });
  return true;
}

/* 단계 이동 */

function reachable(step) {
  const docs = ctx.work.docs;
  if (step === 2) return (state.sample || (health.ai && $("agree").checked))
    && docs.some((d) => d.pages.length) && !docs.some((d) => d.status === "opening");
  return step === 1 || docs.some((d) => d.values || (step === 3 && ["reading", "failed"].includes(d.status)));
}

function go(step, push = true) {
  cancelSample();
  if (step === 1) state.sample = false;
  state.step = reachable(step) ? step : 1;
  const place = { step: state.step, domain: state.domain, sample: state.sample, internal: push || history.state?.internal };
  const address = state.sample ? `#sample-${state.domain}-${state.step}` : location.pathname;
  history[push ? "pushState" : "replaceState"](place, "", address);
  draw();
  ctx.say("");
  document.querySelector("main").scrollTop = 0;
  if (push && !document.querySelector("dialog[open]")) $(`title-${state.step}`).focus({ preventScroll: true });
}

function draw() {
  for (const step of [1, 2, 3, 4]) $(`step-${step}`).hidden = step !== state.step;
  drawSteps();
  $("sample").hidden = !state.sample;
  if (state.step === 1) drawStart(); else ctx.redraw(state.step);
}

function drawSteps() {
  $("steps").hidden = state.step === 1;
  $("steps").value = state.step;
  $("back").hidden = state.step === 1;
  $("screen").textContent = ["", "끝값", "개인정보 가리기", "값 확인", "비교 결과"][state.step];
  document.title = `${$("screen").textContent} · ${ctx.rules.title}`;
}

function cancelSample() {
  sampleRequest++;
  $("to-sample").removeAttribute("aria-busy");
  $("to-sample").disabled = false;
}

async function openSample(domain, step, push = true) {
  const request = ++sampleRequest;
  $("to-sample").disabled = true;
  $("to-sample").setAttribute("aria-busy", "true");
  ctx.say("예시 문서를 불러오는 중입니다.");
  try {
    const told = state.works[`sample-${domain}`] ? null : await call(`/api/sample/${domain}`);
    if (request !== sampleRequest) return;
    Object.assign(state, { domain, sample: true });
    if (told) {
      ctx.work.docs = told.files.map((f) => newDoc({
        name: f.file_name, pages: f.pages, masks: masksOf(f.pages), values: f.values, warnings: f.warnings, status: "done" }));
    }
    go(step, push);
  } catch (error) {
    if (request === sampleRequest) ctx.say(error.message);
  } finally {
    if (request === sampleRequest) cancelSample();
  }
}

/** 뒤로 가기, 새로 고침, 예시 주소로 바로 들어온 경우. */
function restore(place) {
  const [, domain, step] = location.hash.match(/^#sample-(\w+)-([1-4])$/) ?? [];
  if (Object.hasOwn(health.domains, domain)) return openSample(domain, Number(step), false);
  if (place) state.domain = place.domain;
  state.sample = false;
  return go(place?.step ?? 1, false);
}

/* 1 파일 */

function drawStart() {
  $("file-count").textContent = `${ctx.work.docs.length} / ${health.limits.files}`;
  for (const radio of $("domains").querySelectorAll("input")) radio.checked = radio.value === state.domain;
  $("hint").textContent = ctx.rules.hint;
  fill($("picked"), ctx.work.docs.map((doc) => el("li", null,
    el("span", null, doc.name || `${ctx.name(doc)} (직접 입력)`),
    el("span", { class: "soft" }, doc.status === "opening" ? "여는 중" : amount(doc)),
    button("지우기", () => {
      ctx.work.docs.splice(ctx.work.docs.indexOf(doc), 1);
      draw();
      $("files").focus();
    }, "link"),
    doc.error && doc.status === "broken" && el("span", { class: "bad" }, doc.error))));
}

const amount = (doc) => (!doc.pages.length ? "" : doc.pages[0].image ? `${doc.pages.length}쪽` : `시트 ${doc.pages.length}개`);

function pick(files) {
  cancelSample();
  const { files: most, mb } = health.limits;
  const room = most - ctx.work.docs.length;
  const docs = [...files].slice(0, room).map((file) => newDoc({ file, name: file.name, status: "opening" }));
  ctx.work.docs.push(...docs);
  ctx.say(files.length > room ? `한 번에 ${most}개까지 비교합니다. 나머지 파일은 올리지 않았습니다.` : "");
  for (const doc of docs) open(doc, mb);
  drawStart();
}

async function open(doc, mb) {
  try {
    if (doc.file.size > mb * 1024 * 1024) throw new Error(`파일이 ${mb}MB를 넘습니다. 필요한 쪽만 저장해서 올려 주세요.`);
    const form = new FormData();
    form.append("file", doc.file);
    const { pages } = await call("/api/prepare", form);
    Object.assign(doc, { pages, masks: masksOf(pages), status: "ready" });
  } catch (error) {
    Object.assign(doc, { status: "broken", error: error.message });
  }
  if (state.step === 1) draw();
}

/** 아직 읽지 않은 파일은 새로 고른 분야로 따라간다. */
function choose(domain) {
  cancelSample();
  ctx.say("");
  const old = ctx.work;
  const moving = old.docs.filter((d) => !d.values && d.status !== "reading");
  state.domain = domain;
  const fits = moving.slice(0, health.limits.files - ctx.work.docs.length);
  old.docs = old.docs.filter((d) => !fits.includes(d));
  ctx.work.docs.push(...fits);
  history.replaceState({ step: 1, domain, sample: false }, "", location.pathname);
  draw();
}

function toMask() {
  const docs = ctx.work.docs;
  const why = docs.some((d) => d.status === "opening") ? "파일을 여는 중입니다. 잠시만 기다려 주세요."
    : !docs.some((d) => d.pages.length) ? "비교할 파일을 먼저 골라 주세요. 파일이 없으면 직접 입력할 수 있습니다."
      : !health.ai ? "지금은 자동으로 읽을 수 없습니다. \"직접 입력하기\"는 그대로 쓸 수 있습니다."
        : !$("agree").checked ? "외부 AI로 보내는 데 동의해야 자동으로 읽을 수 있습니다. 동의하지 않으면 직접 입력할 수 있습니다." : "";
  if (why) ctx.say(why); else go(2);
}

function toHand() {
  const docs = ctx.work.docs;
  if (docs.some((d) => d.status === "opening")) return ctx.say("파일을 여는 중입니다. 잠시만 기다려 주세요.");
  if (!docs.length) docs.push(newDoc(), newDoc());
  docs.filter((d) => !d.values).forEach(byHand);
  return go(3);
}

/* 시작 */

function listen() {
  $("back").addEventListener("click", () => {
    if (history.state?.internal) history.back();
    else go(reachable(state.step - 1) ? state.step - 1 : 1, false);
  });
  $("leave-sample").addEventListener("click", () => go(1));
  $("to-mask").addEventListener("click", toMask);
  $("to-hand").addEventListener("click", toHand);
  $("to-sample").addEventListener("click", () => openSample(state.domain, 2));
  $("agree").addEventListener("change", () => { ctx.say(""); draw(); });
  for (const id of ["files", "camera"]) $(id).addEventListener("change", (e) => {
    if (e.target.files.length) pick(e.target.files);
    e.target.value = "";
  });
  for (const name of ["dragover", "dragleave", "drop"]) {
    window.addEventListener(name, (e) => {       // 상자 밖에 놓아도 브라우저가 파일을 열어 버리지 않게 한다
      e.preventDefault();
      $("drop").classList.toggle("over", name === "dragover");
      if (name === "drop" && state.step === 1 && !document.querySelector("dialog[open]") && e.dataTransfer.files.length) pick(e.dataTransfer.files);
    });
  }
  window.addEventListener("popstate", (e) => {
    if (dismissReview()) return;
    if (e.state?.sheet && state.step === 3) {
      Object.assign(ctx.work.view, { open: true, ...e.state.sheet });
      ctx.redraw(3);
    } else restore(e.state);
  });
  window.addEventListener("beforeunload", (e) => {
    const mine = Object.entries(state.works).filter(([key]) => !key.startsWith("sample-")).flatMap(([, w]) => w.docs);
    if (mine.some((d) => d.values && filled(d.values))) e.preventDefault();
  });
}

const symbols = {
  purchase: ["단가와 부가세", "M5 2h10l5 5v15H5z", "M14 2v6h6 M9 12h7 M9 16h4"],
  subscription: ["월 요금과 위약금", "M3 3Q3 1 5 1H19Q21 1 21 3V21Q21 23 19 23H5Q3 23 3 21Z",
    "M7 5h3 M16 5h1 M17 14a5 5 0 1 1-10 0 5 5 0 1 1 10 0 M8 14q2-1 4 0t4 0"],
  wedding: ["기본가와 추가금", "M1 9l5-6h12l5 6-11 13z", "M2 9h20 M12 21 8 9l4-6 4 6z"],
  rental: ["렌트료와 선납금", "M1 18v-6l4-8h14l4 8v6h-2v3h-4v-3H7v3H3v-3z",
    "M5 10l2-4h10l2 4z M5 14h2 M17 14h2"],
};

function domainOption([value, { title }]) {
  const [description, base, detail] = symbols[value] ?? ["금액과 조건", ...symbols.purchase.slice(1)];
  return el("label", null,
    el("input", { type: "radio", name: "domain", value, class: "away", change: () => choose(value) }),
    el("svg:svg", { viewBox: "0 0 24 24", "aria-hidden": "true" },
      el("svg:path", { d: base, fill: "currentColor" }),
      el("svg:path", { d: detail, stroke: "white", fill: "none", "stroke-width": 1.5, "stroke-linecap": "round" })),
    el("strong", null, title), el("span", { class: "small" }, description));
}

async function start() {
  fill($("connection"), "비교 분야를 불러오는 중입니다.");
  try {
    health = await call("/api/health");
  } catch {
    fill($("connection"), "서버에 연결하지 못했습니다. ", button("다시 시도", start, "main"));
    return;
  }
  $("connection").hidden = true;
  $("step-1").hidden = false;
  document.querySelector(".consent").hidden = !health.ai;
  $("manual-info").hidden = !!health.ai;
  $("to-mask").hidden = !health.ai;
  if (!health.ai) {
    $("to-hand").className = "main";
    $("start-dock").append($("to-hand"));
  }
  const { files, mb, pages } = health.limits;
  $("limits").textContent = `최대 ${files}개 · 파일당 ${mb}MB · ${pages}쪽까지`;
  fill($("domains"), Object.entries(health.domains).map(domainOption));
  listen();
  draw();
  await restore(null);
}

for (const b of document.querySelectorAll("[data-dialog]")) b.addEventListener("click", () => $(b.dataset.dialog).showModal());
for (const b of document.querySelectorAll("dialog .close")) b.addEventListener("click", () => b.closest("dialog").close());
// 키보드가 차지한 영역을 제외하고 앱과 편집판의 높이를 맞춘다.
const viewport = window.visualViewport;
function fitScreen() {
  if (!viewport || viewport.scale !== 1) return;
  document.documentElement.style.setProperty("--screen-height", `${viewport.height}px`);
  document.documentElement.style.setProperty("--screen-top", `${viewport.offsetTop}px`);
  if (document.activeElement.matches("input, select")) document.activeElement.scrollIntoView({ block: "nearest" });
}
viewport?.addEventListener("resize", fitScreen);
viewport?.addEventListener("scroll", fitScreen);
fitScreen();
start();
