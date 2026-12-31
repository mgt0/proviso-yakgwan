// 화면 2. 보내기 전에 개인정보를 가린다. 자동으로 찾은 칸을 보여 주고, 남은 곳은 직접 칠하게 한다.
import { button, el, fill, grid, place, sheet } from "./dom.js";

const LEAST_HEIGHT = 0.016;      // 직접 칠한 칸의 최소 높이(긴 변의 비율). 글자 윤곽이 남지 않을 만큼
const LEAST_DRAG = 0.008;        // 이보다 짧게 끌면 그냥 누른 것으로 본다

export const masksOf = (pages) => pages.flatMap((p) => p.masks.map((m) => ({ ...m, page: p.page, on: true, mine: false })));

/** 서버에 보내는 가린 자리. 지난번에 보낸 것과 같은지도 이 글로 견준다. */
export const sentAs = (doc) => JSON.stringify(doc.masks.filter((m) => m.on)
  .map(({ page, box, cell }) => (cell ? { page, cell } : { page, box })));

export function drawMask(ctx, body) {
  const docs = ctx.work.docs.filter((d) => d.pages.length);
  const view = ctx.work.view;
  const doc = docs.find((d) => d.id === view.doc) ?? docs[0];
  const page = doc.pages[Math.min(view.page ?? 1, doc.pages.length) - 1];
  const again = (next, focus) => {
    Object.assign(view, next);
    drawMask(ctx, body);
    if (focus) body.querySelector(focus)?.focus();
  };
  (view.seen ??= new Set()).add(`${doc.id}/${page.page}`);

  fill(body,
    docs.length > 1 && el("div", { class: "tabs", role: "group", "aria-label": "파일" }, docs.map((d) => el("button", {
      type: "button", "aria-pressed": String(d === doc), click: () => again({ doc: d.id, page: 1, painting: false, zoom: 1 }, ".tabs [aria-pressed=true]"),
    }, d.name))),
    el("div", { class: "masking" },
      el("div", null,
        doc.pages.length > 1 && el("p", { class: "turn" },
          el("button", { type: "button", disabled: page.page === 1, click: () => again({ page: page.page - 1, painting: false }) }, "이전 쪽"),
          `${page.page} / ${doc.pages.length}쪽`,
          el("button", { type: "button", disabled: page.page === doc.pages.length, click: () => again({ page: page.page + 1, painting: false }) }, "다음 쪽")),
        page.image ? [
          el("div", { class: "tools" },
            el("button", { id: "paint", type: "button", "aria-pressed": String(!!view.painting),
              click: () => again({ painting: !view.painting }, "#paint") }, view.painting ? "칠하기 켜짐" : "칠하기 꺼짐"),
            el("button", { id: "zoom-out", type: "button", "aria-label": "축소", disabled: !(view.zoom > 1),
              click: () => again({ zoom: view.zoom - .5 }, view.zoom === 1.5 ? "#zoom-in" : "#zoom-out") }, "−"),
            el("span", null, `${(view.zoom || 1) * 100}%`),
            el("button", { id: "zoom-in", type: "button", "aria-label": "확대", disabled: view.zoom >= 3,
              click: () => again({ zoom: (view.zoom || 1) + .5 }, view.zoom === 2.5 ? "#zoom-out" : "#zoom-in") }, "+")),
          el("div", { class: "preview" }, picture(doc, page, again, view))
        ] : table(doc, page, again)),
      side(doc, page, again)),
    footer(ctx, docs));
  const preview = body.querySelector(".preview");
  if (preview) {
    // 드래그 직후 Chrome이 합성 click을 생략하는 경우에도 짧은 탭만 한 번 처리한다.
    const tools = body.querySelector(".tools");
    let start;
    tools.addEventListener("touchstart", (e) => {
      start = e.touches.length === 1 ? e.touches[0] : null;
    }, { passive: true });
    tools.addEventListener("touchend", (e) => {
      const end = e.changedTouches[0];
      const target = e.target.closest("button");
      if (!target || !start || !e.cancelable || Math.hypot(end.clientX - start.clientX, end.clientY - start.clientY) > 10) return;
      e.preventDefault();
      target.click();
    }, { passive: false });
    preview.scrollLeft = page.scrollX || 0;
    preview.scrollTop = page.scrollY || 0;
    preview.addEventListener("scroll", () => {
      page.scrollX = preview.scrollLeft;
      page.scrollY = preview.scrollTop;
    });
  }
  const tabs = body.querySelector(".tabs");
  const active = tabs?.querySelector("[aria-pressed=true]");
  if (active) tabs.scrollLeft = active.offsetLeft - tabs.offsetLeft;
}

/* 가린 곳 목록 */

function side(doc, page, again) {
  const on = doc.masks.filter((m) => m.on).length;
  const add = () => {
    const mask = mine(page, [page.width * 0.35, page.height * 0.48, page.width * 0.65, page.height * 0.52]);
    doc.masks.push(mask);
    again({}, `[data-mask="${mask.id}"]`);
  };
  return el("div", null,
    el("details", { class: "mask-list", open: doc.listOpen, toggle: (e) => {
      if (e.target.isConnected) doc.listOpen = e.target.open;
    } },
    el("summary", { id: "masked" }, `가린 곳 ${on}개`),
    !doc.masks.length && el("p", { class: "soft" }, "아직 가린 곳이 없어요."),
    el("ul", { class: "lines" }, doc.masks.map((m) => el("li", null,
      el("span", { class: m.on ? null : "soft", "data-off": !m.on }, m.mine ? "직접 가림" : m.type),
      el("span", { class: "soft" }, m.cell ? `${m.cell} 칸` : `${m.page}쪽`),
      button(m.mine ? "지우기" : m.on ? "되돌리기" : "다시 가리기", () => {
        if (m.mine) doc.masks.splice(doc.masks.indexOf(m), 1); else m.on = !m.on;
        again({}, "#masked");
      }, "link"))))),
    page.image
      ? [el("p", null, "칠하기를 켜고 가릴 곳을 드래그하세요. 끄면 문서를 밀어 볼 수 있습니다."),
        el("p", null, button("칸 추가", add)),
        el("p", { class: "small soft key-help" }, "추가한 칸은 화살표로 옮기고, Shift와 화살표로 크기를 바꾸고, Delete로 지웁니다.")]
      : el("p", null, "더 가릴 칸이 있으면 표에서 누르세요."),
    page.image && !page.has_text && el("p", null, el("b", null, "사진이나 스캔한 쪽은 자동으로 찾지 못합니다. 직접 칠해 주세요.")));
}

let count = 0;
const mine = (page, box) => ({ id: `mine-${++count}`, type: "직접 가림", page: page.page, box, on: true, mine: true });

/* 쪽 그림 */

function picture(doc, page, again, view) {
  const area = sheet(page, doc.masks.filter((m) => !m.mine));
  area.classList.toggle("paint", !!view.painting);
  area.style.width = `${100 * (view.zoom || 1)}%`;
  area.querySelector("img").style.aspectRatio = `${page.width} / ${page.height}`;
  area.append(...doc.masks.filter((m) => m.mine && m.page === page.page).map((m) => handle(doc, m, page, again)));

  let from = null;
  let ghost = null;
  const spot = (e) => {
    const r = area.getBoundingClientRect();
    const inside = (n) => Math.min(1, Math.max(0, n));
    return [inside((e.clientX - r.left) / r.width), inside((e.clientY - r.top) / r.height)];
  };
  const stop = () => { ghost?.remove(); from = ghost = null; };
  area.addEventListener("pointerdown", (e) => {
    if (!view.painting || e.button !== 0 || !e.isPrimary || e.target.closest("button")) return;
    from = spot(e);
    area.setPointerCapture(e.pointerId);
  });
  area.addEventListener("pointermove", (e) => {
    const box = from && dragged(from, spot(e), page);
    if (!box) return;
    if (!ghost) area.append(ghost = el("span", { class: "mask ghost" }));
    place(ghost, box, page);
  });
  area.addEventListener("pointerup", (e) => {
    const box = from && dragged(from, spot(e), page);
    stop();
    if (!box) return;
    // 손을 뗀 문서와 도구막대를 유지해 다음 터치가 같은 요소에 전달되게 한다.
    const mask = mine(page, box);
    doc.masks.push(mask);
    area.append(handle(doc, mask, page, again));
    area.closest(".masking").lastElementChild.replaceWith(side(doc, page, again));
  });
  area.addEventListener("pointercancel", stop);        // 휴대폰에서 세로로 밀어 넘기는 중
  return area;
}

/** 끈 두 점을 문서 좌표(왼쪽 아래가 원점)의 칸으로. */
function dragged([x1, y1], [x2, y2], { width, height }) {
  if (Math.max(Math.abs(x1 - x2), Math.abs(y1 - y2)) < LEAST_DRAG) return null;
  const least = LEAST_HEIGHT * Math.max(width, height);
  const center = (x1 + x2) * width / 2;
  const halfWidth = Math.max(Math.abs(x1 - x2) * width, least) / 2;
  const middle = (1 - (y1 + y2) / 2) * height;
  const half = Math.max(Math.abs(y1 - y2) * height, least) / 2;
  return [Math.max(0, center - halfWidth), Math.max(0, middle - half), Math.min(width, center + halfWidth), Math.min(height, middle + half)];
}

/** 직접 칠한 칸. 키보드로도 옮기고 줄이고 지울 수 있다. */
function handle(doc, mask, page, again) {
  const node = place(el("button", { type: "button", class: "mask mine", "data-mask": mask.id, "aria-label": "직접 가린 칸" }), mask.box, page);
  node.addEventListener("keydown", (e) => {
    if (e.key === "Delete" || e.key === "Backspace") {
      doc.masks.splice(doc.masks.indexOf(mask), 1);
      again({}, "#masked");
      return;
    }
    const [dx, dy] = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, 1], ArrowDown: [0, -1] }[e.key] ?? [];
    if (dx === undefined) return;
    e.preventDefault();
    const step = Math.max(page.width, page.height) * 0.01;
    let [left, bottom, right, top] = mask.box;
    if (e.shiftKey) {                                  // 왼쪽 위를 두고 오른쪽 아래를 늘리거나 줄인다
      right = Math.min(page.width, Math.max(left + step, right + dx * step));
      bottom = Math.max(0, Math.min(top - LEAST_HEIGHT * Math.max(page.width, page.height), bottom + dy * step));
    } else {
      const x = Math.min(page.width - right, Math.max(-left, dx * step));
      const y = Math.min(page.height - top, Math.max(-bottom, dy * step));
      [left, bottom, right, top] = [left + x, bottom + y, right + x, top + y];
    }
    mask.box = [left, bottom, right, top];
    place(node, mask.box, page);
  });
  return node;
}

/* 엑셀 */

function table(doc, page, again) {
  const here = doc.masks.filter((m) => m.page === page.page);
  const flip = (name, hidden) => {
    const found = here.filter((m) => m.cell === name && !m.mine);
    for (const m of found) m.on = !hidden;
    if (hidden) doc.masks = doc.masks.filter((m) => !(m.mine && m.page === page.page && m.cell === name));
    else if (!found.length) doc.masks.push({ ...mine(page), cell: name });
    again({}, `[data-cell="${name}"]`);
  };
  return el("div", { class: "wide" }, el("p", { class: "soft" }, page.title),
    grid(page, page.rows, here.filter((m) => m.on), null, (cell, hidden) => el("button", {
      type: "button", "data-cell": cell.cell, "aria-pressed": String(hidden), "aria-label": `${cell.cell} ${cell.text} 가리기`,
      click: () => flip(cell.cell, hidden) }, hidden ? "가림" : cell.text)));
}

/* 보내기 */

function footer(ctx, docs) {
  if (ctx.sample) {
    return [el("p", null, "예시 문서는 외부로 보내지 않습니다. 미리 만들어 둔 값을 엽니다."),
      el("p", { class: "actions dock" }, button("값 확인으로", () => ctx.go(3), "main"))];
  }
  const changed = docs.filter((d) => d.file && d.sent !== sentAs(d));
  const lost = changed.filter((d) => d.values);
  const unseen = docs.flatMap((d) => d.pages.filter((p) => !ctx.work.view.seen.has(`${d.id}/${p.page}`)).map((p) => `${d.name} ${p.page}쪽`));
  const send = () => {
    ctx.read(changed);
    ctx.go(3);
  };
  return [
    unseen.length > 0 && el("p", null, `아직 보지 않은 쪽이 ${unseen.length}개 있습니다: ${unseen.slice(0, 3).join(", ")}${unseen.length > 3 ? " 등" : ""}`),
    lost.length > 0 && el("p", null, `다시 읽으면 고치거나 입력한 값이 사라집니다: ${lost.map((d) => d.name).join(", ")}`),
    el("p", { class: "actions dock" }, changed.length
      ? button(lost.length ? "가린 채로 다시 보내기" : "가린 채로 보내기", send, "main")
      : button("값 확인으로", () => ctx.go(3), "main"))];
}
