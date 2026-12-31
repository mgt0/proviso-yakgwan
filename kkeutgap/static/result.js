// 화면 4. 순위, 기준 금액, 기간 그래프, 물어볼 것, 저장. 금액은 계산하지 않고 서버가 준 것만 보여 준다.
import { chart } from "./chart.js";
import { UNITS, button, el, fill, howTo, num, parse, put, won } from "./dom.js";

// 모르는 값의 이름이 값 확인 표의 줄 이름과 다른 것
const PLACES = { "초과 주행료": "초과 1km당", "해지 수수료": "해지 수수료율", "선납금 공제 여부": "월 렌트료는",
  "부가세 포함 여부": "부가세", "위약금": "위약금률" };

function reviewPlace(values, name) {
  // 같은 보류 사유라도 계산에 필요한 두 값 중 먼저 빠진 칸을 연다.
  const missing = (cell) => !["matched", "user"].includes(cell?.status) || typeof cell.value !== "number";
  if (name === "품목 금액" && !values.items?.length) return "품목 추가";
  if (name === "위약금" && missing(values.list_monthly)) return "할인 전 월 요금";
  if (name === "초과 주행료" && missing(values.annual_km)) return "1년 약정 거리";
  return Object.hasOwn(PLACES, name) ? PLACES[name] : name;
}

/** 들어올 때와 선택을 바꿀 때마다 서버가 다시 계산한다. keep이면 새 답이 올 때까지 옛 결과를 둔다. */
export async function drawResult(ctx, body, keep = false) {
  const { work } = ctx;
  const title = document.getElementById("title-4");
  if (!keep) {
    title.textContent = "결과";
    fill(body, title, el("p", null, "계산하는 중입니다."));
  }
  let fresh = false;
  let failed = null;
  try {
    fresh = await ctx.compare();
  } catch (error) {
    failed = error;
  }
  if (ctx.work !== work) return;
  if (failed) {
    title.textContent = "결과";
    fill(body, title, el("p", null, failed.message), el("p", { class: "actions" },
      button("값 확인으로", () => ctx.go(3), "main"),
      failed.code !== "NOTHING_TO_COMPARE" && button("다시 계산", () => drawResult(ctx, body))));
  } else if (fresh) {
    const focus = body.contains(document.activeElement) && document.activeElement.id;
    draw(ctx, body, title);
    if (focus) document.getElementById(focus)?.focus();
  }
}

function draw(ctx, body, title) {
  const { result, options } = ctx.work;
  const again = () => drawResult(ctx, body, true);
  const filters = el("details", { class: "filters", open: body.querySelector(".filters")?.open },
    el("summary", null, "비교 조건 변경"), choices(ctx, again));
  const leader = el("ol", { class: "ranks leader" });
  const others = el("ol", { class: "ranks others", start: 2 });
  const waiting = el("ol", { class: "ranks waiting" });
  const afterGraph = el("div", { class: "explanation" });
  const sums = el("div");
  const graph = result.limit && graphOf(result);

  const paint = (view, month) => {
    title.textContent = headline(view, month);
    const list = ranks(ctx, view, month, again, title);
    const detail = [];
    fill(leader);
    fill(others);
    fill(waiting);
    for (const row of [...list.children]) {
      if (row.classList.contains("pending")) {
        waiting.append(row);
        continue;
      }
      for (const note of row.querySelectorAll("p.side")) {
        const name = row.querySelector(".who")?.textContent;
        if (name) note.prepend(`${name} · `);
        detail.push(note);
        note.remove();
      }
      if (row.querySelector(".sum")) (leader.childElementCount ? others : leader).append(row);
    }
    fill(afterGraph, view.close && el("p", null, view.close), detail);
    fill(sums, [...view.ranked, ...view.waiting].map((v) => sumTable(v, result.vendors.length > 1)));
    graph?.move(month, result.vendors.length > 1 ? view.ranked.filter((r) => r.rank === 1).map((r) => r.vendor) : result.vendors);
  };
  const pick = (month) => {
    options.months = month;                             // 저장할 엑셀도 같은 달로 만든다
    paint(result.by_month[month - 1], month);
  };

  fill(body,
    el("div", { class: "outcome" }, title, leader),
    others,
    graph && el("div", { class: "timeline" }, period(result, pick), graph.node),
    waiting,
    ctx.rules.options.length > 0 && filters,
    afterGraph,
    result.notes.length > 0 && el("ul", null, result.notes.map((text) => el("li", null, text))),
    result.limit && el("details", { class: "block" }, el("summary", null, "달마다 표로 보기"), monthTable(result)),
    el("details", { class: "block", id: "sums" }, el("summary", null, "계산 내역"), sums),
    result.questions.length > 0 && questions(ctx, result),
    result.caution.length > 0 && el("div", { class: "block" }, el("h2", null, "알아 둘 것"), el("ul", null, result.caution.map((text) => el("li", null, text)))),
    el("p", null, madeFrom(ctx)),
    button("인쇄", () => window.print(), "print link"),
    el("p", { class: "actions dock" }, button("엑셀로 저장", () => save(ctx), "main")));
  if (result.limit) pick(result.months); else paint(result, null);
}

function headline(view, month) {
  if (view.headline) return view.headline;
  if (!view.ranked.length) return "아직 총액을 정할 수 없습니다.";
  return month ? `${month}개월 사용 총액` : "총액";
}

function madeFrom(ctx) {
  if (ctx.sample) return "예시 문서에 미리 만들어 둔 값으로 계산했습니다.";
  return ctx.work.used.every((d) => d.status === "hand") ? "사용자가 직접 입력한 값으로 계산했습니다."
    : "AI가 읽은 값을 사용자가 확인한 결과입니다.";
}

/* 선택 */

function choices(ctx, again) {
  const { options } = ctx.work;
  const set = (key, value) => {
    if (value === null || value.length === 0) delete options[key]; else options[key] = value;
    ctx.say("");
    again();
  };
  const field = (o) => {
    const id = `option-${o.key}`;
    if (o.kind === "choice") {
      return el("label", null, o.label, el("select", { id, change: (e) => set(o.key, e.target.value) },
        Object.entries(o.choices).map(([value, text]) => el("option", { value, selected: value === options[o.key] }, text))));
    }
    if (o.kind === "skip") return skips(ctx, o, (names) => set(o.key, names));
    return el("label", null, o.label, el("input", { id, type: "text", inputmode: "numeric", autocomplete: "off",
      value: options[o.key] === undefined ? "" : num(options[o.key]),
      change: (e) => {
        const value = parse("won", e.target.value.replace(/km$/i, ""));
        if (value === undefined) ctx.say(`${o.label}: 숫자로 적어 주세요. 예: 20,000`); else set(o.key, value);
      } }), UNITS[o.kind]);
  };
  return el("div", { class: "options" }, ctx.rules.options.map(field));
}

function skips(ctx, option, set) {
  const { names } = ctx.rules.rows.find((r) => r.kind === "extras");
  const others = ctx.docs.flatMap((d) => d.values.items.filter((i) => i.key === "other").map((i) => i.label));
  const all = [...new Set([...Object.values(names), ...others])];
  const off = new Set(ctx.work.options[option.key]);
  return el("fieldset", null, el("legend", null, option.label), all.map((name, i) => el("label", null,
    el("input", { type: "checkbox", id: `skip-${i}`, checked: off.has(name), change: (e) => {
      if (e.target.checked) off.add(name); else off.delete(name);
      set([...off]);
    } }), name)));
}

/** 부가세를 넣고 비교한 것인지처럼, 금액이 무엇을 기준으로 한 것인지. */
const basis = (ctx) => ctx.rules.options.filter((o) => o.kind === "choice")
  .map((o) => `${o.choices[ctx.work.options[o.key]] ?? Object.values(o.choices)[0]} 기준입니다.`).join(" ");

/* 순위 */

function ranks(ctx, view, month, again, title) {
  const { result, used } = ctx.work;
  const many = result.vendors.length > 1;
  const notes = (v) => v.notes.length > 0 && el("p", { class: "side small soft" }, v.notes.join(" "));
  const done = !many && month && view.ranked.length ? alone(result, month)
    : view.ranked.map((r) => el("li", { class: r.rank === 1 ? "first" : null },
      el("span", null, many ? `${r.rank}위` : "총액"), el("span", { class: "who" }, r.vendor), el("span", { class: "sum" }, won(r.total)),
      el("span", { class: "more soft" }, r.diff > 0 && `+${won(r.diff)}`), notes(r)));
  return el("ol", { class: "ranks" }, done,
    !many && month && view.ranked.length > 0 && view.ranked[0].notes.length > 0 && el("li", null, notes(view.ranked[0])),
    view.waiting.map((w, i) => el("li", { class: "pending" },
      el("span", null, many ? "순위 보류" : "총액 보류"), el("span", { class: "who" }, w.vendor),
      el("span", { class: "sum" }, won(w.known), more(w.unknown)),
      el("div", { class: "side" }, el("p", { class: "threshold" }, waitText(w)), w.wins_below > 0 && el("span", { class: "small soft" }, ` ${basis(ctx)}`),
        settle(ctx, w, used[result.vendors.indexOf(w.vendor)], `try-${i}`, again, title)),
      notes(w))));
}

const more = (names) => (names.length > 2 ? ` + ${names[0]} 외 ${names.length - 1}개` : names.map((n) => ` + ${n}`).join(""));

/** 한 곳만 올렸으면 견줄 업체가 없다. 고른 달, 만기, 일시불을 나란히 본다. */
function alone(result, month) {
  const [name] = result.vendors;
  const series = result.monthly[name];
  const base = result.baselines[name];
  const rows = [
    [month < result.limit ? `${month}개월째에 해지` : `만기까지 ${month}개월`, series[month - 1]],
    month < result.limit && [`만기까지 ${result.limit}개월`, series.at(-1)],
    base && [base.label, base.values[month - 1]]].filter(Boolean);
  return rows.map(([label, amount], i) => el("li", { class: i ? null : "first" },
    el("span", { class: "who whole" }, label), el("span", { class: "sum" }, amount === null ? "모름" : won(amount)),
    el("span", { class: "more" })));
}

/** 문장 가운데 기준 금액만 크게. */
function waitText(w) {
  const amount = w.wins_below > 0 && won(w.wins_below);
  const parts = amount ? w.text.split(amount) : [w.text];
  return parts.length === 2 ? [parts[0], el("span", { class: "below" }, amount), parts[1]] : w.text;
}

/* 모르는 값 하나를 그 자리에서 넣어 본다. 여러 개거나 금액이 아니면 값 확인의 그 칸으로 보낸다 */

function settle(ctx, w, doc, id, again, title) {
  const toReview = (find) => {
    Object.assign(ctx.work.view, { at: doc.id, line: null, find });
    ctx.go(3);
  };
  if (w.pending) return el("p", { class: "try" }, button("값 확인하기", () => toReview(null)));
  const [name] = w.unknown;
  const holder = w.unknown.length === 1 && holderOf(ctx.rules, doc.values, name);
  if (!holder) return el("p", { class: "try" }, button("값 확인에서 넣기", () => toReview(reviewPlace(doc.values, name))));

  const amount = el("input", { id, type: "text", inputmode: "numeric", autocomplete: "off", "aria-describedby": `${id}-bad`,
    value: holder.amount.value === null ? "" : num(holder.amount.value) });
  const vat = "vat" in holder && el("select", { "aria-label": "부가세" },
    el("option", { value: "included" }, "부가세 포함"), el("option", { value: "separate" }, "부가세 별도"));
  const bad = el("span", { class: "bad", id: `${id}-bad` });
  const enter = (e) => {
    e.preventDefault();
    const value = parse("won", amount.value);
    if (value === undefined || value === null) {
      bad.textContent = howTo("won");
      amount.focus();
      return;
    }
    put(holder.amount, value);
    if ("state" in holder) holder.state = value ? "separate" : "included";
    if (vat) holder.vat = vat.value;
    holder.add?.();
    ctx.say(`${w.vendor}의 ${name}에 ${won(value)}을 넣었습니다. 값 확인에서 고칠 수 있습니다.`);
    title.focus();
    again();
  };
  return el("form", { class: "try", submit: enter }, el("label", { for: id }, `${name}${topic(name)} 물어봤다면`),
    el("span", { class: "money" }, amount, "원"), vat, el("button", null, "넣고 다시 계산"), bad);
}

/** 받침이 있으면 "을", 없으면 "를". */
const topic = (word) => ((word.charCodeAt(word.length - 1) - 0xac00) % 28 > 0 ? "을" : "를");

/** 모르는 값의 이름으로 그 금액이 든 자리를 찾는다. 금액 하나로 정해지지 않는 값이면 null. */
function holderOf(rules, values, name) {
  const row = rules.rows.find((r) => r.label === name && ["won", "extra"].includes(r.kind));
  if (row) return row.kind === "extra" ? values[row.key] : { amount: values[row.key] };
  const names = rules.rows.find((r) => r.kind === "extras")?.names ?? {};
  const key = Object.keys(names).find((k) => names[k] === name);
  if (!key) return values.items?.find((i) => i.key === "other" && i.label === name) ?? null;
  const item = { key, label: name, state: "not_mentioned", amount: { value: null, status: "missing" } };
  return values.items.find((i) => i.key === key) ?? Object.defineProperty(item, "add", { value: () => values.items.push(item) });
}

/* 기간 */

function period(result, pick) {
  const current = el("output", { class: "current-amount", for: "months months-typed" });
  const update = (month) => {
    const first = result.by_month[month - 1].ranked[0];
    current.textContent = first ? won(first.total) : "총액 보류";
  };
  update(result.months);
  const range = el("input", { type: "range", id: "months", min: "1", max: result.limit, value: result.months,
    "aria-valuetext": `${result.months}개월` });
  const typed = el("input", { type: "number", id: "months-typed", "aria-label": "개월 수", min: "1", max: result.limit, value: result.months });
  const move = (from, to) => {
    const month = Number(from.value);
    if (!Number.isInteger(month) || month < 1 || month > result.limit) return;
    to.value = month;
    range.setAttribute("aria-valuetext", `${month}개월`);
    update(month);
    pick(month);
  };
  range.addEventListener("input", () => move(range, typed));
  typed.addEventListener("input", () => move(typed, range));
  typed.addEventListener("change", () => { typed.value = range.value; });
  return el("div", { class: "period" }, el("label", { for: "months" }, "사용 기간"), current,
    el("span", null, typed, ` / ${result.limit}개월`), range);
}

const seriesOf = ({ vendors, monthly, baselines, limit }) => [
  ...vendors.map((name) => ({ name, values: monthly[name].slice(0, limit) })),
  ...(vendors.length === 1 && baselines[vendors[0]] ? [{ name: baselines[vendors[0]].label, values: baselines[vendors[0]].values }] : [])];

const graphOf = (result) => chart(seriesOf(result),
  `1개월부터 ${result.limit}개월까지, 그달에 그만두면 모두 얼마를 내는지 그린 그래프입니다. 같은 값이 아래 표에 있습니다.`,
  result.vendors.length === 1 ? result.baselines[result.vendors[0]]?.flips : result.flips);

function monthTable(result) {
  const series = seriesOf(result);
  return el("div", { class: "wide" }, el("table", { class: "months" },
    el("thead", null, el("tr", null, el("th", { scope: "col" }, "해지하는 달"), series.map((s) => el("th", { scope: "col" }, s.name)))),
    el("tbody", null, Array.from({ length: result.limit }, (_, i) => el("tr", null,
      el("th", { scope: "row" }, `${i + 1}개월`),
      series.map((s) => el("td", null, s.values[i] === null ? "모름" : num(s.values[i]))))))));
}

/* 근거와 물어볼 것 */

const sumTable = (v, named) => el("table", { class: "sum-lines" },
  named && el("caption", null, v.vendor),
  el("tbody", null, v.lines.map(([name, amount]) => el("tr", null, el("th", { scope: "row" }, name), el("td", null, num(amount)))),
    el("tr", null, el("th", { scope: "row" }, v.unknown ? `지금까지 확인된 합계${more(v.unknown)}` : "총액"), el("td", null, won(v.total ?? v.known)))));

function questions(ctx, result) {
  const byVendor = Map.groupBy(result.questions, (q) => q.vendor);
  const copy = async (e, texts) => {
    try {
      await navigator.clipboard.writeText(texts.join("\n"));
      e.target.textContent = "복사함";
      setTimeout(() => { e.target.textContent = "복사"; }, 2000);
      ctx.say("질문을 복사했습니다.");
    } catch {
      ctx.say("복사하지 못했습니다. 질문을 직접 골라 복사해 주세요.");
    }
  };
  return el("div", { class: "block" }, el("h2", null, "업체에 물어볼 것"), [...byVendor].map(([vendor, list]) => {
    const texts = list.map((q) => q.text);
    return el("div", { class: "asks" },
      el("div", null, result.vendors.length > 1 && el("h3", null, vendor), el("ul", null, texts.map((text) => el("li", null, text)))),
      el("button", { type: "button", class: "copy", "aria-label": `${vendor}에 물어볼 것 복사`, click: (e) => copy(e, texts) }, "복사"));
  }));
}

/* 저장과 인쇄 */

async function save(ctx) {
  const { options, used } = ctx.work;
  try {
    const blob = await ctx.call("/api/export", { domain: ctx.domain, options, quotes: used.map((d) => d.values) });
    const url = URL.createObjectURL(blob);
    el("a", { href: url, download: "끝값_비교.xlsx" }).click();
    setTimeout(() => URL.revokeObjectURL(url), 10_000);
    ctx.say("엑셀 파일로 저장했습니다.");
  } catch (error) {
    ctx.say(error.message);
  }
}

// 종이에는 접힌 계산 내역도 나오게 한다
const sumsBox = () => document.getElementById("sums");
let closed = false;
addEventListener("beforeprint", () => { closed = sumsBox() && !sumsBox().open; if (closed) sumsBox().open = true; });
addEventListener("afterprint", () => { if (closed) sumsBox().open = false; });
