// 화면 조각을 만드는 도구와 값 표기. 문서에서 온 글은 글자로만 넣는다(HTML로 해석하지 않는다).
const SVG = "http://www.w3.org/2000/svg";

/** 요소를 만든다. 함수로 준 속성은 이벤트로 붙이고, "svg:"로 시작하면 SVG 요소로 만든다. */
export function el(tag, props, ...children) {
  const node = tag.startsWith("svg:") ? document.createElementNS(SVG, tag.slice(4)) : document.createElement(tag);
  for (const [key, value] of Object.entries(props ?? {})) {
    if (value === null || value === undefined || value === false) continue;
    if (typeof value === "function") node.addEventListener(key, value);
    else node.setAttribute(key, value === true ? "" : value);
  }
  node.append(...kept(children));
  return node;
}

const kept = (children) => children.flat(Infinity).filter((c) => c !== null && c !== undefined && c !== false);

export const fill = (node, ...children) => node.replaceChildren(...kept(children));

export const button = (text, click, look) => el("button", { type: "button", class: look, click }, text);

export const num = (n) => n.toLocaleString("ko-KR", { maximumFractionDigits: 2 });
export const won = (n) => `${num(n)}원`;

export const UNITS = { won: "원", months: "개월", km: "km", percent: "%" };

/** 표에 보일 글. 금액은 열이 모두 원이라 단위를 붙이지 않는다. */
export function show(kind, value, choices) {
  if (value === null || value === undefined) return "";
  if (kind === "choice") return choices[value] ?? String(value);
  if (typeof value !== "number") return String(value);
  return num(value) + (kind === "won" ? "" : UNITS[kind] ?? "");
}

const RULES = {
  won: [/원$/, 0, 1e12, true, "0 이상의 원 단위 숫자로 적어 주세요. 예: 150,000"],
  months: [/개월$/, 1, 120, true, "1부터 120 사이의 개월 수로 적어 주세요."],
  km: [/km$/i, 0, 1e12, true, "숫자나 \"무제한\"으로 적어 주세요. 예: 20,000"],
  percent: [/%$/, 0, 100, false, "0부터 100 사이의 숫자로 적어 주세요. 예: 30"],
  qty: [/(?!)/, 0, 1e12, false, "수량을 숫자로 적어 주세요. 예: 10"],
};
export const howTo = (kind) => RULES[kind][4];

/** 사람이 친 글을 값으로. 빈칸은 null, 알아볼 수 없으면 undefined. */
export function parse(kind, text) {
  const typed = text.trim();
  if (!typed) return null;
  if (!RULES[kind] || (kind === "km" && typed === "무제한")) return typed;
  const [unit, least, most, whole] = RULES[kind];
  const digits = typed.replace(unit, "").trim();
  if (!/^(\d+|\d{1,3}(,\d{3})+)(\.\d+)?$/.test(digits)) return undefined;
  const n = Number(digits.replaceAll(",", ""));
  return n < least || n > most || (whole && !Number.isInteger(n)) ? undefined : n;
}

/* 값 한 칸을 고친다. 처음 읽은 값은 따로 두어 고친 뒤에도 함께 보여 준다 */

const readValue = new WeakMap();

export function put(cell, value) {
  if (!readValue.has(cell)) readValue.set(cell, cell.value);
  if (value === null) Object.assign(cell, { value, status: "missing" });
  else if (value !== cell.value || cell.status !== "matched") Object.assign(cell, { value, status: "user" });
}
export const firstRead = (cell) => (readValue.has(cell) ? readValue.get(cell) : cell.value);

/** 쪽 그림 위에 놓을 자리. 서버 좌표는 왼쪽 아래가 원점이라 위아래를 뒤집는다. */
export function place(node, [left, bottom, right, top], page) {
  Object.assign(node.style, {
    left: `${(left / page.width) * 100}%`, top: `${(1 - top / page.height) * 100}%`,
    width: `${((right - left) / page.width) * 100}%`, height: `${((top - bottom) / page.height) * 100}%`,
  });
  return node;
}

/** 가린 칸을 검게 덮은 쪽 그림. 엑셀은 표로 그린다. */
export function sheet(page, masks, mark) {
  const here = masks.filter((m) => m.on && m.page === page.page);
  if (!page.image) return grid(page, page.rows, here, mark);
  return el("div", { class: "sheet" },
    el("img", { src: page.image, alt: `${page.page}쪽 그림`, draggable: "false" }),
    here.map((m) => place(el("span", { class: "mask" }), m.box, page)),
    mark && place(el("span", { class: "mark" }), mark, page));
}

/** 엑셀 줄을 열에 맞춰 놓은 표. 칸을 어떻게 그릴지는 draw로 바꾼다. */
export function grid(page, rows, masks, mark, draw = (cell, hidden) => (hidden ? "가림" : cell.text)) {
  const column = (name) => name.replace(/\d+$/, "");
  const columns = [...new Set(page.rows.flat().map((c) => column(c.cell)))]
    .sort((a, b) => a.length - b.length || (a < b ? -1 : 1));
  const hidden = new Set(masks.map((m) => m.cell));
  return el("table", { class: "cells" }, el("tbody", null, rows.map((row) => {
    const byColumn = new Map(row.map((c) => [column(c.cell), c]));
    return el("tr", null, columns.map((name) => {
      const cell = byColumn.get(name);
      const look = cell && [hidden.has(cell.cell) && "hidden", cell.cell === mark && "marked"].filter(Boolean).join(" ");
      return el("td", { class: look || null }, cell && draw(cell, hidden.has(cell.cell)));
    }));
  })));
}
