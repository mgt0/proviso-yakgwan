// 기간 그래프. 몇 개월째에 그만두면 모두 얼마를 내는지 업체마다 선 하나로 그린다.
import { el, num } from "./dom.js";

const HEIGHT = 192;
const LETTER = 15;                                     // 글자 크기(px). 한글 한 자의 폭과 거의 같다
const DASHES = [null, "9 5", "3 5", "14 4 3 4", "6 3"]; // 색을 못 봐도 구분되게 선 모양을 달리한다

/** lines: [{name, values}], 모르는 달은 null. move(고른 달, 주황으로 그릴 이름들)로 다시 그린다. */
export function chart(lines, title, flips = []) {
  const node = el("div", { class: "chart" });
  const known = lines.filter((l) => l.values.some((v) => v !== null));
  if (!known.length) {
    node.textContent = "기간별 총액을 계산할 수 있는 업체가 없습니다. 값 확인에서 빠진 항목을 입력하세요.";
    return { node, move() {} };
  }
  let at = null;
  const draw = () => { if (at && node.clientWidth) node.replaceChildren(plot(known, at, node.clientWidth, title, flips)); };
  new ResizeObserver(draw).observe(node);
  return { node, move(month, lead) { at = { month, lead }; draw(); } };
}

const amount = (n) => (n >= 1e8 ? `${num(n / 1e8)}억` : n >= 1e4 ? `${num(n / 1e4)}만` : num(n));

/** 눈금이 서너 칸 나오는 1, 2, 5 단위의 간격. */
function stepOf(most) {
  const unit = 10 ** Math.floor(Math.log10(most / 3));
  return [1, 2, 5, 10].find((n) => n * unit >= most / 3) * unit;
}

function plot(lines, { month, lead }, width, title, flips) {
  const months = Math.max(...lines.map((l) => l.values.length));
  const most = Math.max(1000, ...lines.flatMap((l) => l.values));
  const step = stepOf(most);
  const ticks = Array.from({ length: Math.ceil(most / step) + 1 }, (_, i) => i * step);
  const letters = Math.min(Math.max(...lines.map((l) => l.name.length)), Math.floor((width * 0.3) / LETTER));
  const [left, right, up, down] = [LETTER * 4, (letters + 1) * LETTER, flips.length ? 32 : LETTER, LETTER * 2];
  const x = (m) => left + ((m - 1) / Math.max(1, months - 1)) * (width - left - right);
  const y = (v) => up + (1 - v / ticks.at(-1)) * (HEIGHT - up - down);
  const text = (props, words) => el("svg:text", props, words);

  const room = Math.min(6, Math.max(1, Math.floor((width - left - right) / 56)));
  const every = [1, 3, 6, 12, 24, 36, 60].find((n) => months / n <= room) ?? 60;
  const drawn = lines.map((l, i) => ({ ...l, i, first: lead.includes(l.name) })).sort((a, b) => b.first - a.first);

  return el("svg:svg", { viewBox: `0 0 ${width} ${HEIGHT}`, height: HEIGHT, role: "img", "aria-label": title },
    ticks.map((v) => [
      el("svg:line", { class: "axis", x1: left, x2: width - right, y1: y(v), y2: y(v) }),
      text({ x: left - 8, y: y(v) + 5, "text-anchor": "end" }, amount(v))]),
    Array.from({ length: Math.floor(months / every) }, (_, i) => (i + 1) * every).map((m) =>
      text({ x: x(m), y: HEIGHT - 6, "text-anchor": m === months ? "end" : "middle" }, `${m}개월`)),
    flips.map((m, i) => [
      el("svg:line", { class: "now", "stroke-dasharray": "3 4", x1: x(m), x2: x(m), y1: up, y2: HEIGHT - down }),
      (!i || x(m) - x(flips[i-1]) > 60) && text({ x: x(m), y: 17, "text-anchor": "middle" }, `${m}개월`),
    ]),
    el("svg:line", { class: "now", x1: x(month), x2: x(month), y1: up, y2: HEIGHT - down }),
    drawn.map((l, i) => el("svg:path", { class: l.first ? "lead" : null, "stroke-dasharray": DASHES[i % DASHES.length],
      d: l.values.map((v, i) => (v === null ? "" : `${i && l.values[i - 1] !== null ? "L" : "M"}${x(i + 1)} ${y(v)}`)).join("") })),
    drawn.filter((l) => (l.values[month - 1] ?? null) !== null).map((l) =>
      el("svg:circle", { class: l.first ? "lead" : null, cx: x(month), cy: y(l.values[month - 1]), r: l.first ? 7 : 5 })),
    apart(drawn.map((l) => ({ ...l, at: y(l.values.findLast((v) => v !== null)) })), HEIGHT - down, up).map((l) =>
      text({ class: l.first ? "lead-name" : null, x: width - right + 8, y: l.at + 5 },
        l.name.length > letters ? `${l.name.slice(0, letters - 1)}…` : l.name)));
}

/** 선 끝에 적는 이름이 겹치지 않게 아래에서부터 밀어 올린다. */
function apart(names, floor, top) {
  const sorted = names.sort((a, b) => b.at - a.at);
  let last = floor + LETTER * 1.3;
  for (const n of sorted) last = n.at = Math.min(n.at, last - LETTER * 1.3);
  for (const n of sorted) n.at += Math.max(0, top - last);
  return sorted;
}
