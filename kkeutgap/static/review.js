// 화면 3. 업체 한 곳의 값과 원문을 대조하고 편집판에서 고친다.
import { UNITS, button, el, fill, firstRead, grid, howTo, num, parse, put, sheet, show } from "./dom.js";

const TAGS = { check: "확인 필요", missing: "문서에 없음", typed: "직접 입력", seen: "확인함" };
const MODES = { separate: "따로 냅니다", included: "총액에 들어 있습니다", not_mentioned: "모릅니다" };
const VATS = { included: "부가세 포함", separate: "부가세 별도", unknown: "부가세 모름" };

let again = () => {};
const CURRENT = ".cell[tabindex='0']";
const TYPING = ".panel input, .panel select";
const editorSheet = el("dialog", { id: "review-sheet", "aria-label": "원문 확인과 값 편집",
  cancel: (event) => { event.preventDefault(); history.back(); } });
document.body.append(editorSheet);
let returnToCell;

export function dismissReview() {
  if (!editorSheet.open) return false;
  editorSheet.close();
  fill(editorSheet);
  returnToCell();
  returnToCell = null;
  return true;
}

const changed = (cell) => firstRead(cell) !== cell.value;
const newCell = () => ({ value: null, status: "missing" });

/* 표의 한 칸이 가리키는 것: 보일 글(text), 그 안의 값들(cells), 고치는 칸(fields)과 저장(save).
   ask는 값이 모자라 적어 달라고 할 칸, optional은 비어 있어도 되는 칸, told는 처음 읽은 값을 적는 법 */

const TARGETS = {
  text: (row, values) => ({
    text: [values[row.key] ?? ""], cells: [],
    fields: [{ name: "value", label: row.label, value: values[row.key] }],
    save: (v) => { values[row.key] = v.value; },
  }),
  list: (row, values) => ({
    text: [values[row.key].join(", ")], cells: [],
    fields: [{ name: "value", label: row.label, value: values[row.key].join(", ") || null, hint: "쉼표로 나눠 적습니다." }],
    save: (v) => { values[row.key] = (v.value ?? "").split(",").map((t) => t.trim()).filter(Boolean); },
  }),
  extra: (row, values) => extra(row.label, values[row.key]),
  bands,
};

function single(row, values) {
  const cell = values[row.key];
  return {
    text: [show(row.kind, cell.value, row.choices)], cells: [cell],
    fields: [{ name: "value", label: row.label, kind: row.kind, value: cell.value, choices: row.choices }],
    save: (v) => put(cell, v.value),
    told: (value) => show(row.kind, value, row.choices),
  };
}

/** 배송비나 헬퍼비처럼 "포함"일 수도, 따로 낼 수도, 문서에 없을 수도 있는 돈. */
function extra(label, holder, onSave) {
  const { amount } = holder;
  const taxed = "vat" in holder;
  const text = amount.value === 0 ? ["포함"]
    : amount.value !== null ? [num(amount.value), taxed && VATS[holder.vat]]
      : holder.state === "separate" ? ["별도, 금액 없음"] : [""];
  return {
    text, cells: [amount], told: (value) => (value === 0 ? "포함" : num(value)),
    ask: (amount.value === null && holder.state === "separate") || (taxed && amount.value > 0 && holder.vat === "unknown"),
    fields: [
      { name: "mode", label, choices: MODES, value: amount.value === 0 ? "included" : amount.value !== null ? "separate" : holder.state === "separate" ? "separate" : "not_mentioned" },
      { name: "amount", label: "금액", kind: "won", value: amount.value || null },
      taxed && { name: "vat", label: "부가세", choices: VATS, value: amount.value ? holder.vat : "included" },
    ].filter(Boolean),
    link(input) {                                       // 금액을 치면 "따로", 포함이나 모름을 고르면 금액을 비운다
      input.amount.addEventListener("input", () => { if (input.amount.value) input.mode.value = "separate"; });
      input.mode.addEventListener("change", () => { if (input.mode.value !== "separate") input.amount.value = ""; });
    },
    save(v) {
      holder.state = v.mode;
      put(amount, v.mode === "included" ? 0 : v.mode === "separate" ? v.amount : null);
      if (taxed) holder.vat = v.vat;
      onSave?.(v);
    },
  };
}

/** 개월 구간마다 다른 월 요금이나 위약금률. */
function bands(row, values, oneMore) {
  const list = values[row.key];
  const kind = row.unit === "percent" ? "percent" : "won";
  const from = Math.min(120, (list.at(-1)?.to_month ?? 0) + 1);
  const draft = list.length && !oneMore ? list
    : [...list, { from_month: from, to_month: Math.max(from, values.term.value ?? from), value: newCell() }];
  return {
    text: list.length ? list.map((b) => `${b.from_month}~${b.to_month}개월 ${show(kind, b.value.value) || "모름"}`) : [""],
    cells: list.map((b) => b.value),
    fields: draft.flatMap((b, i) => [
      { name: `from${i}`, label: draft.length > 1 ? `${i + 1}구간 첫 달` : "첫 달", kind: "months", value: b.from_month },
      { name: `to${i}`, label: "마지막 달", kind: "months", value: b.to_month },
      { name: `value${i}`, label: row.label, kind, value: b.value.value, hint: draft.length > 1 && i === draft.length - 1 && "비워 두면 그 구간은 지워집니다." }]),
    save(v) {
      values[row.key] = draft.filter((b, i) => {
        put(b.value, v[`value${i}`]);
        Object.assign(b, { from_month: v[`from${i}`], to_month: v[`to${i}`] });
        return b.from_month && b.to_month && b.value.value !== null;
      });
    },
    oneMore: list.length > 0 && "구간 추가",
  };
}

/* 품목: 업체마다 이름이 다를 수 있어 띄어쓰기를 뺀 이름으로 같은 줄에 놓는다 */

const squeeze = (text) => (text ?? "").replace(/\s+/g, "").toLowerCase();

function byLine(items, nameOf, same) {
  const out = new Map();
  for (const item of items) {
    let id = squeeze(nameOf(item));
    id = same?.get(id) ?? id;
    while (out.has(id)) id += "'";                      // 한 문서에 같은 이름이 또 있으면 다음 줄에
    out.set(id, item);
  }
  return out;
}

function product(item, label, values) {
  const list = values.items;
  const fresh = !item;
  const it = item ?? { name: label, spec: null, qty: newCell(), unit_price: newCell(), amount: newCell() };
  const both = it.qty.value !== null && it.unit_price.value !== null;
  const own = squeeze(it.name) !== squeeze(label) && it.name;
  const line = !both || it.amount.status === "check";
  return {
    text: fresh ? ["없음"] : [
      both ? `${num(it.qty.value)} x ${num(it.unit_price.value)}` : show("won", it.unit_price.value ?? it.amount.value),
      line && both && it.amount.value !== null && `줄 합계 ${num(it.amount.value)}`,
      [own, it.spec].filter(Boolean).join(", ")],
    cells: fresh ? [] : both && !line ? [it.qty, it.unit_price] : [it.qty, it.unit_price, it.amount], optional: fresh,
    fields: [
      { name: "name", label: "품목", value: it.name || null },
      { name: "spec", label: "규격", value: it.spec },
      { name: "qty", label: "수량", kind: "qty", value: it.qty.value },
      { name: "unit_price", label: "단가", kind: "won", value: it.unit_price.value },
      line && { name: "amount", label: "줄 합계", kind: "won", value: it.amount.value, hint: "수량과 단가가 있으면 그 곱으로 계산합니다." },
    ].filter(Boolean),
    save(v) {
      Object.assign(it, { name: v.name ?? it.name ?? "품목", spec: v.spec });
      put(it.qty, v.qty);
      put(it.unit_price, v.unit_price);
      if (line) put(it.amount, v.amount);
      if (fresh) list.push(it);
    },
    remove: !fresh && (() => list.splice(list.indexOf(it), 1)),
  };
}

function surcharge(item, key, label, values) {
  const holder = item ?? { key, label, state: "not_mentioned", amount: newCell() };
  return extra(label, holder, () => { if (!item) values.items.push(holder); });
}

/** 표의 줄. at(values)는 그 업체의 칸이다. */
function linesOf(ctx, docs) {
  const { same } = ctx.work;
  return ctx.rules.rows.flatMap((row) => {
    if (row.kind === "items") {
      const labels = new Map(docs.flatMap((d) => [...byLine(d.values.items, (i) => i.name, same)]).reverse().map(([id, i]) => [id, i.name]));
      const first = [...new Set(docs.flatMap((d) => [...byLine(d.values.items, (i) => i.name, same).keys()]))];
      return [
        ...first.map((id) => ({ id: `item-${id}`, item: id, kind: row.kind, label: labels.get(id),
          at: (values) => product(byLine(values.items, (i) => i.name, same).get(id), labels.get(id), values) })),
        { id: "add", label: "품목 추가", at: (values) => ({ ...product(null, "", values), text: ["추가"] }) }];
    }
    if (row.kind === "extras") {
      const others = (values) => byLine(values.items.filter((i) => i.key === "other"), (i) => i.label);
      const names = new Map(docs.flatMap((d) => [...others(d.values)]).map(([id, i]) => [id, i.label]));
      return [
        ...Object.entries(row.names).map(([key, label]) => ({ id: key, label, kind: row.kind,
          at: (values) => surcharge(values.items.find((i) => i.key === key), key, label, values) })),
        ...[...names].map(([id, label]) => ({ id: `other-${id}`, label, kind: row.kind,
          at: (values) => { const item = others(values).get(id); return { ...surcharge(item, "other", label, values), optional: !item }; } })),
        { id: "add", label: "항목 추가", at: addSurcharge }];
    }
    return [{ id: row.key, label: row.label, kind: row.kind, at: (values, oneMore) => (TARGETS[row.kind] ?? single)(row, values, oneMore) }];
  });
}

function addSurcharge(values) {
  const holder = { key: "other", label: "", state: "not_mentioned", amount: newCell() };
  const target = extra("내는 방법", holder, (v) => { if (v.name) values.items.push({ ...holder, label: v.name }); });
  return { ...target, text: ["추가"], cells: [], optional: true, fields: [{ name: "name", label: "항목 이름", value: null }, ...target.fields] };
}

function stateOf(target) {
  if (target.optional) return "";
  if (target.cells.some((c) => c.status === "check")) return "check";
  if (!target.text[0]) return "missing";
  if (target.cells.some(changed)) return "typed";
  return target.cells.some((c) => c.status === "user") ? "seen" : "";
}

/* 화면 */

export function drawReview(ctx, body) {
  again = () => ctx.redraw(3);
  if (ctx.work.docs.some((d) => d.status === "reading")) return drawReading(ctx, body);
  const docs = ctx.docs;
  const failed = ctx.work.docs.filter((d) => d.status === "failed" && !d.values);
  if (!docs.length) {
    fill(body, failures(ctx, failed), el("p", null, "값을 직접 입력하거나 예시 문서로 먼저 해 볼 수 있습니다."),
      el("p", { class: "actions" },
        button("모두 직접 입력", () => { failed.forEach(ctx.byHand); again(); }, "main"),
        button("예시 문서로 해 보기", () => ctx.openSample())));
    return undefined;
  }
  return drawTable(ctx, body, docs, failed);
}

function drawReading(ctx, body) {
  const words = { reading: "읽는 중", done: "끝", failed: "읽지 못함", hand: "직접 입력" };
  fill(body,
    el("p", { role: "status" }, "숫자를 읽은 뒤 원문에 정말 있는지 코드가 다시 찾습니다."),
    el("ul", { class: "lines" }, ctx.work.docs.filter((d) => words[d.status]).map((d) => el("li", null,
      el("span", null, d.name || ctx.name(d)), el("b", null, words[d.status])))),
    ctx.work.docs.some((d) => d.slow && d.status === "reading") && el("p", null, "처음 쓰는 분야는 더 걸릴 수 있습니다."));
}

const failures = (ctx, failed) => failed.length > 0 && el("ul", { class: "lines" }, failed.map((d) => el("li", null,
  el("span", null, d.name),
  button("다시 읽기", () => { ctx.read([d]); again(); }),
  button("직접 입력", () => { ctx.byHand(d); again(); }),
  el("span", { class: "bad" }, d.error))));

// 같은 성격의 이웃한 줄만 묶어 원래의 방향키 이동 순서를 보존한다.
function grouped(rows, render) {
  const groups = [];
  for (const row of rows) {
    const name = row.kind === "items" ? "품목" : row.kind === "extras" ? "추가 비용"
      : ["text", "months", "list"].includes(row.kind) ? "계약 조건" : "금액과 조건";
    if (groups.at(-1)?.name !== name) groups.push({ name, lines: [] });
    groups.at(-1).lines.push(row);
  }
  return groups.map(({ name, lines }) => el("div", { class: "value-group" },
    el("table", { class: "values" },
      el("caption", { class: lines.length === 1 ? "away" : null }, name),
      el("tbody", null, lines.map(render)))));
}

function drawTable(ctx, body, docs, failed) {
  const { work } = ctx;
  const view = work.view;
  const lines = linesOf(ctx, docs);
  const isCheck = (line, doc) => stateOf(line.at(doc.values)) === "check";
  const checks = lines.flatMap((line) => docs.filter((d) => isCheck(line, d)).map((d) => ({ line: line.id, doc: d.id })));
  const asked = view.find && lines.find((l) => l.label === view.find);
  view.find = null;
  if (asked) {                                          // 결과 화면에서 "이 값을 넣어 달라"고 온 경우
    Object.assign(view, { line: asked.id, open: true, edit: true, only: false });
  } else if (!view.line && checks.length) {
    Object.assign(view, { line: checks[0].line, at: checks[0].doc, open: false });
  }
  const doc = docs.find((d) => d.id === view.at) ?? docs[0];
  const rows = lines.filter((l) => l.id !== "add" && (!view.only || isCheck(l, doc)));
  if (view.open && !rows.length && view.only) {
    view.open = false;
    if (history.state?.sheet) history.replaceState({ ...history.state, sheet: null }, "");
  }
  const add = !view.only && lines.find((l) => l.id === "add");
  const line = add && view.open && view.line === "add" ? add : rows.find((l) => l.id === view.line) ?? rows[0];

  const redraw = (next, focus = CURRENT) => {
    Object.assign(view, { oneMore: false }, next);
    if (editorSheet.open && !view.open) return history.back();
    drawReview(ctx, body);
    if (editorSheet.open) {
      if (focus === TYPING) editorSheet.querySelector(TYPING)?.focus();
    } else if (focus) (body.querySelector(focus) ?? body.querySelector("#add-line, .tabs [aria-pressed=true], .dock button"))?.focus();
  };
  const select = (l, d, open, focus) => redraw({ line: l.id, at: d.id, open, edit: false }, focus);
  /** 확인하거나 고친 뒤 갈 곳. 확인할 칸이 남았으면 다음 확인할 칸, 직접 입력하는 중이면 다음 줄. */
  const settled = (was) => {
    const place = checks.findIndex((c) => c.line === line.id && c.doc === doc.id);
    const next = was === "check" && [...checks.slice(place + 1), ...checks.slice(0, place)][0];
    const below = rows[rows.indexOf(line) + 1];
    ctx.say(was === "check" && !next ? "확인할 값을 모두 봤습니다." : "");
    if (next) redraw({ line: next.line, at: next.doc, open: true, edit: false });
    else if (line.id === "add") redraw({ open: true, edit: false }, TYPING);
    else if (was === "missing" && doc.status === "hand" && below) select(below, doc, true, TYPING);
    else redraw({ edit: false, open: false });
  };
  const onKey = (e, r, c) => {
    const [dr, dc] = { ArrowUp: [-1, 0], ArrowDown: [1, 0], ArrowLeft: [0, -1], ArrowRight: [0, 1] }[e.key] ?? [];
    const next = dr !== undefined && [rows[r + dr], docs[c + dc]];
    if (!next) return;
    e.preventDefault();
    if (!next[0] || !next[1]) return;
    const row = view.only && !isCheck(next[0], next[1]) ? lines.find((l) => isCheck(l, next[1])) : next[0];
    if (row) select(row, next[1], true);
  };
  const cellOf = (l, d) => {
    const target = l.at(d.values);
    const state = stateOf(target);
    const here = l === line && d === doc;
    const open = here && view.open;
    const [main, ...rest] = target.text.filter(Boolean);
    return el("td", { class: open ? "picked" : null }, el("button", {
      type: "button", class: "cell", tabindex: here ? "0" : "-1", "aria-expanded": String(Boolean(open)),
      click: () => select(l, d, !open, !open && (state === "missing" || target.optional) ? TYPING : CURRENT),
      keydown: (e) => onKey(e, rows.indexOf(l), docs.indexOf(d)),
    }, main && el("span", { class: target.optional ? "soft" : null }, main), rest.map((t) => el("span", { class: "soft" }, t)),
      state && state !== "missing" && el("span", { class: `tag ${state}` }, TAGS[state]),
      (state === "missing" || target.ask || target.optional) && el("span", { class: "ask" }, "입력하기")));
  };

  fill(body,
    failures(ctx, failed),
    docs.length > 1 && el("div", { class: "tabs", role: "group", "aria-label": "업체" }, docs.map((d) => el("button", {
      type: "button", "aria-pressed": String(d === doc), click: () => redraw({ at: d.id, edit: false }, ".tabs [aria-pressed=true]") }, ctx.name(d)))),
    el("label", { class: "vendor" }, "업체 이름", vendor(ctx, doc)),
    doc.warnings.map((text) => el("p", { class: "warning" }, text)),
    el("div", { class: "check-count" },
      el("span", { class: "small" }, "금액 단위는 원이에요"),
      (checks.length > 0 || view.only) && el("button", { type: "button", id: "only-check", "aria-pressed": String(Boolean(view.only)),
        click: () => redraw({ only: !view.only }, "#only-check") }, view.only ? "모두 보기" : `확인 필요 ${checks.length}개만 보기`)),
    rows.length ? grouped(rows, (l) => el("tr", { class: l === line && view.open ? "open" : null,
      click: (e) => { if (e.target.closest("th")) e.currentTarget.querySelector(".cell").click(); } },
      el("th", { scope: "row" }, l.label), cellOf(l, doc)))
      : el("p", null, "이 업체에서 확인할 값이 없습니다."),
    add && el("button", { id: "add-line", type: "button", click: () => select(add, doc, true, TYPING) }, add.label),
    pairing(work, lines, docs, redraw),
    el("p", { class: "actions" },
      work.docs.length < ctx.health.limits.files && !ctx.sample && button("업체 추가", () => {
        const added = ctx.byHand(ctx.newDoc());
        work.docs.push(added);
        redraw({ at: added.id, open: false });
      }),
      el("span", { class: "small soft" }, "확인하지 않은 값은 계산에 넣지 않습니다.")),
    el("p", { class: "actions dock" }, button("결과 보기", () => ctx.go(4), "main")));
  const tab = body.querySelector(".tabs [aria-pressed=true]");
  if (tab) tab.parentElement.scrollLeft = tab.offsetLeft - tab.parentElement.offsetLeft;
  if (!view.open || !line) return;

  const place = { ...history.state, sheet: { line: line.id, at: doc.id, edit: !!view.edit } };
  history[history.state?.sheet ? "replaceState" : "pushState"](place, "");
  returnToCell = () => redraw({ open: false, edit: false }, line.id === "add" ? "#add-line" : CURRENT);
  fill(editorSheet,
    el("div", { class: "sheet-head" }, el("b", null, line.label), button("닫기", () => history.back(), "link")),
    panel(ctx, doc, line, line.at(doc.values, view.oneMore), { view, redraw, settled }));
  editorSheet.onkeydown = (e) => {
    if (!e.target.matches("input,select,textarea") && line !== add) onKey(e, rows.indexOf(line), docs.indexOf(doc));
  };
  if (!editorSheet.open) editorSheet.showModal();
  editorSheet.scrollTop = 0;
  editorSheet.querySelector("button").focus({ preventScroll: true });
}

/** 머리칸. 이름은 그 자리에서 고친다. */
const vendor = (ctx, doc) => [
  el("input", { type: "text", value: doc.values.vendor ?? "", placeholder: ctx.name(doc), "aria-label": `업체 ${ctx.docs.indexOf(doc) + 1} 이름`, maxlength: "100",
    change: (e) => {
      doc.values.vendor = e.target.value.trim() || null;
      const tab = document.querySelector("#body-3 .tabs [aria-pressed=true]");
      if (tab) tab.textContent = ctx.name(doc);
    } }),
  doc.name && el("span", { class: "small soft" }, doc.name)];

/** 이름이 다른 같은 품목을 한 줄에 놓는다. 계산에는 영향이 없다. */
function pairing(work, lines, docs, redraw) {
  const items = lines.filter((l) => l.item);
  const alone = items.some((l) => docs.some((d) => l.at(d.values).optional));
  if (docs.length < 2 || (!alone && !work.same.size)) return null;
  const choose = (label) => el("select", { "aria-label": label }, items.map((l) => el("option", { value: l.item }, l.label)));
  const [one, two] = [choose("묶을 품목"), choose("같은 줄에 놓을 품목")];
  if (items.length > 1) two.selectedIndex = 1;
  return el("p", { class: "group" }, alone && items.length > 1 && ["이름만 다른 같은 품목: ", one, two, button("같은 품목으로 묶기", () => {
    if (one.value === two.value) return;
    for (const [from, to] of work.same) if (to === two.value) work.same.set(from, one.value);
    work.same.set(two.value, one.value);
    redraw({}, null);
  })], work.same.size > 0 && button("묶은 것 풀기", () => { work.same.clear(); redraw({}, null); }));
}

/* 원문을 본 뒤 판 하단에서 확인하거나 수정한다. */

function panel(ctx, doc, line, target, { view, redraw, settled }) {
  const state = stateOf(target);
  const editing = view.edit || state === "missing" || target.optional;
  const confirm = () => {
    for (const cell of target.cells) if (cell.status === "check") put(cell, cell.value);
    settled("check");
  };
  const before = target.cells.filter((c) => changed(c) && firstRead(c) !== null).map((c) => (target.told ?? num)(firstRead(c)));
  return el("div", { class: "panel" },
    el("p", { class: "soft" }, ctx.name(doc)),
    !target.optional && el("p", { class: "now" }, target.text.filter(Boolean).join(", ") || TAGS.missing),
    before.length > 0 && el("p", { class: "soft" }, `문서에서 읽은 값 ${before.join(", ")}`),
    el("div", { class: "source" }, origin(doc, target)),
    editing ? editor(target, { redraw, settled, was: state, cancel: view.edit && !target.optional })
      : el("p", { class: "actions" }, button("고치기", () => redraw({ edit: true }, TYPING)),
        button("맞아요", state === "check" ? confirm : () => history.back(), "main")));
}

/** 원문 문구와 그 자리를 잘라 낸 그림. 자리를 모르면 쪽 전체를 펼쳐 볼 수 있게 한다. */
function origin(doc, target) {
  const seen = new Set();
  const found = target.cells.filter((c) => {
    const key = `${c.page}/${c.quote}`;
    return c.quote && !seen.has(key) && seen.add(key);
  });
  const lost = found.some((c) => !c.box && !c.cell);
  const whole = doc.pages.length > 0 && (!found.length || lost) && el("details", { open: doc.status === "hand" },
    el("summary", null, "문서 전체 보기"), el("div", { class: "pages" }, doc.pages.map((p) => sheet(p, doc.masks))));
  return [
    found.map((c) => {
      const page = doc.pages[(c.page ?? 0) - 1];
      const at = c.box ?? c.cell;
      return [el("p", null, `원문${c.page ? ` ${c.page}쪽` : ""} "${c.quote}"`),
        page && at ? snippet(page, doc.masks, at) : el("p", null, el("b", null, "원문에서 이 문구를 찾지 못했습니다. 문서를 보고 확인해 주세요."))];
    }),
    !found.length && target.cells.length > 0 && doc.status !== "hand" && el("p", null, "문서에서 찾지 못한 값입니다."),
    whole];
}

function snippet(page, masks, at) {
  if (!page.image) {
    const row = page.rows.filter((r) => r.some((c) => c.cell === at));
    return el("div", { class: "wide" }, grid(page, row, masks.filter((m) => m.on && m.page === page.page), at));
  }
  const [left, bottom, right, top] = at;
  const width = Math.min(page.width, Math.max((right - left) * 1.15, page.width * 0.55));
  const height = Math.min(page.height, Math.max((top - bottom) * 4, page.height * 0.07));
  const x = Math.min(page.width - width, Math.max(0, (left + right - width) / 2));
  const y = Math.min(page.height - height, Math.max(0, page.height - (top + bottom + height) / 2));
  const crop = el("div", { class: "crop" }, sheet(page, masks, at));
  crop.style.aspectRatio = `${width} / ${height}`;
  Object.assign(crop.firstChild.style, {
    width: `${(page.width / width) * 100}%`, left: `${(-x / width) * 100}%`, top: `${(-y / height) * 100}%` });
  return crop;
}

function editor(target, { redraw, settled, was, cancel }) {
  const input = {};
  const rows = target.fields.map((f) => {
    const id = `field-${f.name}`;
    const bad = el("span", { class: "bad", id: `${id}-bad` });
    input[f.name] = f.choices
      ? el("select", { id }, !(f.value in f.choices) && el("option", { value: "" }, "고르세요"),
        Object.entries(f.choices).map(([value, text]) => el("option", { value, selected: value === f.value }, text)))
      : el("input", { id, type: "text", autocomplete: "off", maxlength: "1000", inputmode: f.kind === "won" ? "numeric" : f.kind && f.kind !== "km" ? "decimal" : null,
        "aria-describedby": `${id}-bad`, value: f.value === null || f.value === undefined ? "" : typeof f.value === "number" ? num(f.value) : f.value });
    return el("div", { class: "field" }, el("label", { for: id }, f.label, UNITS[f.kind] && ` (${UNITS[f.kind]})`), input[f.name], bad,
      f.hint && el("span", { class: "small soft" }, f.hint));
  });
  target.link?.(input);
  const take = () => {
    const values = {};
    let wrong = null;
    for (const f of target.fields) {
      const value = f.choices ? input[f.name].value || null : parse(f.kind, input[f.name].value);
      document.getElementById(`field-${f.name}-bad`).textContent = value === undefined ? howTo(f.kind) : "";
      if (value === undefined) wrong ??= input[f.name];
      values[f.name] = value;
    }
    wrong?.focus();
    if (!wrong) target.save(values);
    return !wrong;
  };
  return el("form", { submit: (e) => { e.preventDefault(); if (take()) settled(was); } }, rows,
    el("p", { class: "actions" }, el("button", { class: "main" }, "저장"),
      cancel && button("취소", () => redraw({ edit: false })),
      target.oneMore && button(target.oneMore, () => { if (take()) redraw({ edit: true, oneMore: true }); }),
      target.remove && button("품목 지우기", () => { target.remove(); redraw({ edit: false, open: false }); })));
}
