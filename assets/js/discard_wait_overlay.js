const protectedAreas = [
  ".game-header .revealed-tiles", ".game-hud-round", ".game-toolbar",
  ".game-actions button", ".declare-yaku button", "[data-game-surface]:not([hidden])",
  ".game-modal-container:not(.inactive)", ".compass", ".felt-player-list",
  ".corner-info:not(.self)", ".pond-region .tile", ".game-board .hand .tile",
  ".hand.self > :is(.calls, .north-exposures) .tile", ".hand.self .tile.selected", ".scryed-tiles .tile",
  ".display-wall .tile-stack:not([data-wall-layers='0'])",
].join(", ");

function clearRightEdge(table, {left, top, bottom, right}, panel) {
  for (const element of table.querySelectorAll(protectedAreas)) {
    if (element === panel) continue;
    const box = element.getBoundingClientRect();
    if (box.width && box.height && box.right > left && box.top < bottom + 3 && box.bottom > top - 3) {
      right = Math.min(right, box.left - 4);
    }
  }
  return right;
}

function fitPreview(slot, table, view) {
  const panel = slot.querySelector(".discard-wait-preview");
  if (!panel) return;

  // CSS fixes the row's origin. Measure only how far its content can extend to the right.
  const {left, top, bottom} = panel.getBoundingClientRect();
  const viewport = view.visualViewport;
  const viewportRight = viewport ? viewport.offsetLeft + viewport.width : view.innerWidth;
  const right = Math.min(table.getBoundingClientRect().right, viewportRight) - 5;
  const edge = clearRightEdge(table, {left, top, bottom, right}, panel);
  const minimum = parseFloat(view.getComputedStyle(panel).minInlineSize);
  panel.style.maxInlineSize = `${Math.max(minimum, edge - left)}px`;
  const scrollable = panel.scrollWidth > panel.clientWidth + 1;
  panel.toggleAttribute("data-wait-scrollable", scrollable);
  if (scrollable) panel.setAttribute("tabindex", "0");
  else panel.removeAttribute("tabindex");
  panel.setAttribute("data-wait-positioned", "");
}

function fitSidePanel(table, board, view) {
  const auto = table.querySelector(".game-auto:not([hidden])");
  const panel = table.querySelector(".game-help:not([hidden])") ?? auto ?? table.querySelector(":scope > .game-wait-score");
  if (!panel?.getClientRects().length || !board) return;

  const {left, top, bottom: panelBottom} = panel.getBoundingClientRect();
  const {right, bottom} = board.getBoundingClientRect();
  const maxHeight = parseFloat(view.getComputedStyle(panel).maxHeight);
  const notes = panel.querySelector(".game-auto-info[open] .game-auto-descriptions");
  const notesHeight = notes ? parseFloat(view.getComputedStyle(notes).maxHeight) || notes.offsetHeight : 0;
  const reserveTop = notes ? notes.getBoundingClientRect().bottom - notesHeight : top;
  const heightLimit = Number.isFinite(maxHeight) ? top + maxHeight : bottom;
  const reserveBottom = Math.min(bottom, panel === auto ? panelBottom : heightLimit);
  const edge = clearRightEdge(table, {left, top: reserveTop, bottom: reserveBottom, right: right - 5}, panel);
  panel.style.setProperty("--game-panel-clear-width", `${Math.max(96, edge - left)}px`);
}

function availablePosition(bounds, width, height, obstacles) {
  const {left, right, top, bottom} = bounds;
  if (left + width > right) return null;
  const blockers = obstacles.filter(box => box.left < left + width && box.right > left);
  const lastRow = bottom - height;
  const rows = [lastRow, ...blockers.map(box => box.top - height)]
    .filter(y => y >= top && y <= lastRow)
    .sort((a, b) => b - a);

  const y = rows.find(y => blockers.every(box => box.bottom <= y || box.top >= y + height));
  return y == null ? null : {x: left, y};
}

function positionLegacyPreview(overlay) {
  const panel = overlay.querySelector(".discard-wait-preview");
  if (!panel) return;

  const table = overlay.parentElement;
  const view = table.ownerDocument.defaultView;
  const viewport = view.visualViewport;
  const viewportLeft = viewport?.offsetLeft ?? 0;
  const viewportTop = viewport?.offsetTop ?? 0;
  const tableRect = table.getBoundingClientRect();
  const hand = table.querySelector(":scope > .hand.self");
  const handTop = hand?.getBoundingClientRect().top ?? tableRect.bottom;
  const bounds = {
    left: Math.max(tableRect.left + 8, viewportLeft + 8),
    right: Math.min(tableRect.right, viewportLeft + (viewport?.width ?? view.innerWidth)) - 8,
    top: Math.max(tableRect.top, viewportTop) + 8,
    bottom: Math.min(tableRect.bottom - 8, viewportTop + (viewport?.height ?? view.innerHeight) - 8, handTop - 4),
  };
  const freeWidth = Math.max(0, bounds.right - bounds.left);
  if (freeWidth < 100 || bounds.bottom <= bounds.top) {
    panel.removeAttribute("data-wait-positioned");
    return;
  }

  const obstacles = [...table.querySelectorAll(".game-header, " + protectedAreas)].flatMap(element => {
    const {left, right, top, bottom, width, height} = element.getBoundingClientRect();
    if (!width || !height) return [];
    const raisedFace = element.classList.contains("selected") ? height / 4 : 0;
    return [{left: left - 4, right: right + 4, top: top - 4 - raisedFace, bottom: bottom + 4}];
  });

  // Use smaller tiles when the panel needs to wrap into a narrower gap.
  let placement;
  for (const cap of [520, 180, 120]) {
    const compact = cap !== 520;
    const width = Math.min(freeWidth, cap);
    panel.style.maxInlineSize = `${width}px`;
    panel.toggleAttribute("data-wait-compact", compact);
    const {width: panelWidth, height} = panel.getBoundingClientRect();
    const position = availablePosition(bounds, panelWidth, height, obstacles);
    if (position && (!placement || position.y + height > placement.bottom + 6)) {
      placement = {...position, bottom: position.y + height, width, compact};
      if (bounds.bottom - placement.bottom < 6) break;
    }
  }

  if (placement) {
    const origin = overlay.getBoundingClientRect();
    panel.style.maxInlineSize = `${placement.width}px`;
    panel.toggleAttribute("data-wait-compact", placement.compact);
    panel.style.setProperty("--wait-x", `${placement.x - origin.left}px`);
    panel.style.setProperty("--wait-y", `${placement.y - origin.top}px`);
  }
  panel.toggleAttribute("data-wait-positioned", !!placement);
}

export const DiscardWaitOverlay = {
  mounted() {
    const table = this.el.closest("#container");
    const inSideRail = this.el.classList.contains("game-wait-slot");
    const view = table.ownerDocument.defaultView;
    this.listeners = new AbortController();
    const options = {signal: this.listeners.signal, passive: true};
    const layout = table.querySelector(inSideRail ? ".game-board-frame" : ":scope > .hand.self");
    this.schedule = () => {
      if (this.frame != null) return;
      this.frame = view.requestAnimationFrame(() => {
        this.frame = null;
        if (inSideRail) {
          fitSidePanel(table, layout, view);
          fitPreview(this.el, table, view);
        } else positionLegacyPreview(this.el);
      });
    };
    this.resize = new ResizeObserver(this.schedule);
    this.resize.observe(table);
    this.resize.observe(this.el);
    if (layout) this.resize.observe(layout);
    this.changes = new MutationObserver(this.schedule);
    this.changes.observe(table, {subtree: true, childList: true, attributes: true, attributeFilter: ["hidden", "open", "aria-pressed"]});
    view.addEventListener("scroll", this.schedule, options);
    view.visualViewport?.addEventListener("scroll", this.schedule, options);
    view.visualViewport?.addEventListener("resize", this.schedule, options);
    this.schedule();
  },
  updated() {
    this.schedule();
  },
  destroyed() {
    this.el.ownerDocument.defaultView.cancelAnimationFrame(this.frame);
    this.resize.disconnect();
    this.changes.disconnect();
    this.listeners.abort();
  },
};
