// If you want to use Phoenix channels, run `mix help phx.gen.channel`
// to get started and then uncomment the line below.
// import "./user_socket.js"

// You can include dependencies in two ways.
//
// The simplest option is to put them in assets/vendor and
// import them using relative paths:
//
//     import "../vendor/some-package.js"
//
// Alternatively, you can `npm install some-package --prefix assets` and import
// them using a path starting with the package name:
//
//     import "some-package"
//

import {DiscardWaitOverlay} from "./discard_wait_overlay";
import {CopyRoomInvite, RoomCreationMods, RoomModPreferences, liveViewStorage, readLanPreferences, readSavedMods} from "./lan_preferences";

let Hooks = {DiscardWaitOverlay, CopyRoomInvite};

function getSortableHoverTarget(elem) {
  if (!elem) return null;
  const isTile = elem.classList.contains("tile");
  const isCall = elem.classList.contains("call");
  if ((isTile || isCall) && elem.attributes.hasOwnProperty("data-id")) return elem;
  return getHoverTarget(elem.parentElement);
}

// sortable.js
window.dragging = false;
import Sortable from "sortablejs";

const CONTROL_SELECTOR = "button, label, input, select, textarea, summary, a, [phx-click], [phx-cancellable-click], [data-game-surface], [data-wait-score-control]";

function listenForInterruption(element, cancel, signal) {
  const doc = element.ownerDocument;
  for (const type of ["blur", "pagehide", "resize", "orientationchange"]) {
    doc.defaultView.addEventListener(type, cancel, {signal});
  }
  doc.addEventListener("visibilitychange", event => {
    if (doc.hidden) cancel(event);
  }, {signal});
}

function restoreDraggedTile(list, {item, oldIndex, newIndex}) {
  if (item.parentElement !== list || oldIndex === newIndex) return;
  const remaining = [...list.children].filter(child => child !== item);
  list.insertBefore(item, remaining[oldIndex] ?? null);
}

function endHandDrag(hook, event, touch) {
  const {el} = hook;
  const end = event.originalEvent;
  if (!end || end.type.endsWith("cancel")) return restoreDraggedTile(el, event);

  const {clientX, clientY} = end.changedTouches?.[0] ?? end;
  if (!Number.isFinite(clientX) || !Number.isFinite(clientY)) return restoreDraggedTile(el, event);

  const hits = el.ownerDocument.elementsFromPoint(clientX, clientY);
  const target = hits[0] ?? null;
  if (target?.closest("[data-wait-score-control]")) return restoreDraggedTile(el, event);
  if (touch ? el.contains(target) : hits.includes(el)) {
    // The server sorts concealed tiles separately from the draw.
    const newIndex = touch
      ? Math.min(event.newIndex, el.querySelectorAll(":scope > .tile:not(.draw)").length - 1)
      : event.newIndex;
    if (touch && (event.item.classList.contains("draw") || event.oldIndex === newIndex)) {
      return restoreDraggedTile(el, event);
    }
    return hook.pushEventTo(el, "reposition", {old: event.oldIndex, new: newIndex, ...event.item.dataset});
  }

  const discard = {index: event.oldDraggableIndex};
  if (!touch) return hook.pushEventTo(el, "play_dragged_tile", discard);

  restoreDraggedTile(el, event);
  const table = el.closest(".felt-game");
  if (table?.hasAttribute("data-riichi-cut")) return hook.pushEvent("cancel_wait_selection", {});
  if (table?.contains(target) &&
      !target.closest(`${CONTROL_SELECTOR}, .hand.self, .game-header, .game-side-tools, .game-actions`) &&
      event.item.getAttribute("phx-cancellable-click") === "play_tile") {
    hook.pushEvent("play_dragged_tile", discard);
  }
}

Hooks.SortableHand = {
  mounted() {
    const doc = this.el.ownerDocument;
    this.dragListeners = new AbortController();
    const {signal} = this.dragListeners;
    this.cancelTouchDrag = () => {
      // Sortable uses touchcancel to clean up its fallback drag.
      if (this.touchDrag && this.el.contains(Sortable.dragged)) {
        doc.dispatchEvent(new Event("touchcancel"));
      }
    };
    doc.addEventListener("pointercancel", event => {
      const touch = this.touchDrag;
      if (touch && (touch.pointerId === event.pointerId ||
          (touch.pointerId == null && event.pointerType === "touch"))) this.cancelTouchDrag();
    }, {capture: true, signal});
    listenForInterruption(this.el, this.cancelTouchDrag, signal);

    // need to not let the liveview send hover diffs while dragging
    // so we manually orchestrate the firing of hover events, instead of using phx-hove
    this.el.addEventListener("mouseenter", e => {
      if (window.dragging) return;
      const target = getSortableHoverTarget(e.target);
      if (target === null) return;
      const ix = target.attributes.getNamedItem("data-id");
      this.pushEventTo(target, target.classList.contains("tile") ? "hover_tile" : "hover_call", {index: +ix.value});
    }, true);
    this.el.addEventListener("mouseleave", e => {
      if (window.dragging) return;
      const target = getSortableHoverTarget(e.target);
      if (target === null) return;
      const ix = target.attributes.getNamedItem("data-id");
      this.pushEventTo(target, "hover_off", {index: +ix.value});
    }, true);

    this.sortable = new Sortable(this.el, {
      animation: 150,
      delay: 0,
      dragClass: "drag-item",
      filter: ".call",
      ghostClass: "drag-ghost",
      fallbackTolerance: 10,
      forceFallback: true,
      sort: true,
      onChoose: ({originalEvent}) => {
        const touch = originalEvent.pointerType === "touch" || originalEvent.type === "touchstart";
        this.touchDrag = touch && this.el.closest(".felt-game") ? {pointerId: originalEvent.pointerId} : null;
      },
      onStart: () => {
        window.dragging = true;
        window.mouseDownElement = null;
      },
      onEnd: e => {
        const touch = !!this.touchDrag;
        this.touchDrag = null;
        window.dragging = false;
        endHandDrag(this, e, touch);
      },
    });
  },
  beforeUpdate() {
    this.cancelTouchDrag();
  },
  disconnected() {
    this.cancelTouchDrag();
  },
  destroyed() {
    this.cancelTouchDrag();
    this.dragListeners.abort();
    if (Sortable.active === this.sortable) window.dragging = false;
    this.sortable.destroy();
  },
}

function getCancellableClickTarget(elem) {
  return elem?.closest("[phx-cancellable-click]") ?? null;
}
function getHoverTarget(elem) {
  return elem?.closest("[phx-hover]") ?? null;
}
function shouldIgnoreDoubleOrRightClick(elem) {
  return Boolean(elem?.closest("label, button, [data-game-surface], [data-wait-score-control], [phx-click], [phx-cancellable-click]"));
}

function pushBoundEvent(hook, element, binding) {
  const params = {};
  for (const attr of element.attributes) {
    if (attr.name.startsWith("phx-value-")) params[attr.name.substring(10)] = attr.value;
  }
  if (element.dataset.savedModRuleset) {
    params.saved_mods = readSavedMods(element.dataset.savedModRuleset);
  }
  const name = element.getAttribute(binding);
  const target = element.getAttribute("phx-target");
  if (target === null) hook.pushEvent(name, params);
  else hook.pushEventTo(target, name, params);
}

window.mouseDownElement = null;
function addCancellableClickListeners() {
  const doc = this.el.ownerDocument;
  let hoverTarget = null;
  let ignoreDoubleClick = false;
  let interrupted = false;
  let lastPressWasTouch = false;
  this.pressListeners = new AbortController();
  const {signal} = this.pressListeners;
  const interrupt = event => {
    if (!this.el.classList.contains("felt-game")) return;
    const touchCancelled = event?.type === "touchcancel" ||
      (event?.type === "pointercancel" && event.pointerType === "touch");
    if (event && !interrupted && (touchCancelled || this.el.hasAttribute("data-riichi-cut")) && this.liveSocket.isConnected()) {
      this.pushEvent("cancel_wait_selection", {});
    }
    window.mouseDownElement = null;
    interrupted = true;
  };
  const beginPress = event => {
    interrupted = false;
    lastPressWasTouch = event.type === "touchstart" || event.pointerType === "touch";
  };
  // Some browsers report a touch-generated dblclick/contextmenu as a MouseEvent.
  const isTouchShortcut = event => this.el.classList.contains("felt-game") &&
    (lastPressWasTouch || event.pointerType === "touch" || event.sourceCapabilities?.firesTouchEvents);
  const canPress = event => !interrupted && !window.dragging &&
    (event.button === 0 || !this.el.classList.contains("felt-game"));
  this.el.addEventListener("pointerdown", beginPress, {signal});
  this.el.addEventListener("touchstart", beginPress, {signal});
  doc.addEventListener("pointercancel", interrupt, {capture: true, signal});
  doc.addEventListener("touchcancel", interrupt, {capture: true, signal});
  doc.addEventListener("mouseup", event => {
    if (!this.el.contains(event.target)) window.mouseDownElement = null;
  }, {capture: true, signal});
  listenForInterruption(this.el, interrupt, signal);
  this.interruptPress = interrupt;

  this.el.addEventListener('mousedown', e => {
    window.mouseDownElement = null;
    if (!canPress(e)) return;
    window.mouseDownElement = getCancellableClickTarget(e.target);
    // prevent double click if the first click was on a button
    ignoreDoubleClick = shouldIgnoreDoubleOrRightClick(e.target);
  });
  this.el.addEventListener('mouseup', e => {
    const pressed = window.mouseDownElement;
    window.mouseDownElement = null;
    if (!pressed || !canPress(e) || pressed !== getCancellableClickTarget(e.target)) return;
    pushBoundEvent(this, pressed, "phx-cancellable-click");
  });
  this.el.addEventListener('dblclick', e => {
    e.preventDefault();
    if (!interrupted && !window.dragging && !isTouchShortcut(e) &&
        !shouldIgnoreDoubleOrRightClick(e.target) && !ignoreDoubleClick) {
      this.pushEvent("double_clicked", {"tag_name": e.target.tagName, "classes": [...e.target.classList]});
    }
  });
  this.el.addEventListener('contextmenu', e => {
    e.preventDefault();
    window.mouseDownElement = null;
    const touch = isTouchShortcut(e);
    if (touch || shouldIgnoreDoubleOrRightClick(e.target)) {
      // A long press on a tile or control may be followed by a compatibility mouseup.
      interrupt(touch ? e : undefined);
      return;
    }
    if (!interrupted && !window.dragging) {
      this.pushEvent("right_clicked", {"tag_name": e.target.tagName, "classes": [...e.target.classList]});
    }
  });
  this.el.addEventListener("click", event => {
    if (!interrupted && !window.dragging && isTouchShortcut(event) && event.target.closest(".game-board") &&
        !event.target.closest(`${CONTROL_SELECTOR}, .tile, .hand`)) {
      this.pushEvent("cancel_wait_selection", {});
    }
  }, {signal});
  this.el.addEventListener('mousemove', e => {
    const target = getHoverTarget(e.target);
    if (target === hoverTarget) return;
    if (hoverTarget?.hasAttribute("phx-hover-off")) pushBoundEvent(this, hoverTarget, "phx-hover-off");
    if (target) pushBoundEvent(this, target, "phx-hover");
    hoverTarget = target;
  });
}
function fitGameMenu(panel, root) {
  const hand = root.querySelector(":scope > .hand.self");
  if (!hand) return;
  const {top, right} = panel.getBoundingClientRect();
  const availableHeight = hand.getBoundingClientRect().top - top - 10;
  panel.style.setProperty("--game-menu-space", `${Math.max(0, availableHeight)}px`);

  const style = getComputedStyle(panel);
  const maxWidth = parseFloat(style.getPropertyValue("--game-menu-max-width"));
  const minWidth = parseFloat(style.getPropertyValue("--game-menu-min-width"));
  const bottom = top + parseFloat(style.maxHeight);
  // Use the outer lane when a full-width menu would sit over another player's tiles.
  let nearestTile = right - maxWidth;
  for (const tile of root.querySelectorAll(".game-board .hand .tile")) {
    const box = tile.getBoundingClientRect();
    if (box.width && box.bottom > top && box.top < bottom && box.left < right) {
      nearestTile = Math.max(nearestTile, box.right + 5);
    }
  }
  const laneWidth = Math.max(0, right - nearestTile);
  const menuWidth = laneWidth >= minWidth ? laneWidth : maxWidth;
  panel.style.setProperty("--game-menu-width", `${menuWidth}px`);
}

function updateGamePanels(hook) {
  const root = hook.el;
  const priorityButton = root.querySelector(
    '.game-actions button:not([phx-value-name="skip"]), .declare-yaku button'
  ) || root.querySelector(".game-actions button");
  const blocked = root.hasAttribute("data-riichi-cut") || !!priorityButton ||
    !!root.querySelector('.game-actions[aria-busy="true"]') ||
    !!root.querySelector(".game-modal-container:not(.inactive)");
  const panels = [...root.querySelectorAll("[data-game-surface]")];
  const open = panels.find(panel => panel.id === hook.openGamePanel);
  const focusBelongsToPanel = open?.contains(document.activeElement) ||
    document.activeElement === hook.gamePanelLauncher;

  if (blocked || !open) hook.openGamePanel = null;
  for (const panel of panels) {
    const shown = panel.id === hook.openGamePanel;
    panel.toggleAttribute("hidden", !shown);
    panel.inert = !shown;
    if (!shown) panel.querySelector(".game-auto-info[open]")?.removeAttribute("open");
    if (shown && panel.classList.contains("game-menu")) fitGameMenu(panel, root);
  }
  if (hook.openGamePanel === "rules-popover") {
    const picker = open.querySelector("[data-game-rule-picker]");
    if (picker) picker.value = hook.openGameRule;
    const title = open.querySelector(".game-panel-header h2");
    for (const category of open.querySelectorAll("[data-rule-category]")) {
      const shown = category.dataset.ruleCategory === hook.openGameRule;
      category.toggleAttribute("hidden", !shown);
      if (shown && title.textContent !== category.dataset.ruleTitle) title.textContent = category.dataset.ruleTitle;
    }
  }
  for (const toggle of root.querySelectorAll("[data-game-panel]")) {
    const selected = toggle.dataset.gamePanel === hook.openGamePanel &&
      (!toggle.dataset.gameRule || toggle.dataset.gameRule === hook.openGameRule);
    toggle.disabled = blocked;
    toggle.setAttribute("aria-expanded", String(selected));
  }

  const copy = root.querySelector("[data-game-log-copy]");
  if (copy && hook.openGamePanel !== "game-tools-menu") {
    copy.toggleAttribute("hidden", true);
    copy.value = "";
  }
  if (blocked && open && focusBelongsToPanel) priorityButton?.focus({preventScroll: true});
}

function syncGameWall(hook) {
  hook.el.querySelector("[data-game-wall-toggle]")?.setAttribute("aria-pressed", String(hook.gameWallVisible));
}

function closeGamePanel(hook, restoreFocus) {
  if (!hook.openGamePanel) return;
  const id = hook.openGamePanel;
  hook.openGamePanel = null;
  hook.openGameRule = null;
  updateGamePanels(hook);
  if (restoreFocus) {
    const launcher = hook.gamePanelLauncher?.getClientRects().length ? hook.gamePanelLauncher :
      [...hook.el.querySelectorAll("[data-game-panel]")].find(button => button.dataset.gamePanel === id && button.getClientRects().length);
    launcher?.focus({preventScroll: true});
  }
}

function mountGamePanels(hook) {
  hook.openGamePanel = null;
  hook.openGameRule = null;
  hook.gamePanelLauncher = null;
  hook.gameWallVisible = false;
  const root = hook.el;
  root.ownerDocument.defaultView.addEventListener("resize", () => {
    if (hook.openGamePanel) updateGamePanels(hook);
  }, {signal: hook.pressListeners.signal});
  root.addEventListener("click", event => {
    if (event.target.closest("[data-game-wall-toggle]")) {
      hook.gameWallVisible = !hook.gameWallVisible;
      syncGameWall(hook);
      hook.pushEvent("cancel_wait_selection", {});
      return;
    }
    const toggle = event.target.closest("[data-game-panel]");
    if (toggle && !toggle.disabled) {
      const id = toggle.dataset.gamePanel;
      const panel = root.querySelector("#" + CSS.escape(id));
      if (!panel) return;
      const rule = toggle.dataset.gameRule || null;
      if (hook.openGamePanel === id && rule === hook.openGameRule) {
        closeGamePanel(hook, true);
        return;
      }
      if (!toggle.closest("[data-game-surface]")) hook.gamePanelLauncher = toggle;
      hook.openGamePanel = id;
      hook.openGameRule = rule;
      updateGamePanels(hook);
      if (!panel.hidden && panel.hasAttribute("tabindex")) {
        if (rule) panel.querySelector(".game-panel-body").scrollTop = 0;
        panel.focus({preventScroll: true});
      }
    } else if (event.target.closest("[data-close-game-panel]")) {
      closeGamePanel(hook, true);
    } else if (!event.target.closest("[data-game-surface]")) {
      closeGamePanel(hook, false);
    }
  });
  root.addEventListener("change", event => {
    if (event.target.matches("[data-game-display-toggle]")) hook.pushEvent("cancel_wait_selection", {});
    const picker = event.target.closest("[data-game-rule-picker]");
    if (!picker || hook.openGamePanel !== "rules-popover") return;
    hook.openGameRule = picker.value;
    picker.closest(".game-panel-body").scrollTop = 0;
    updateGamePanels(hook);
  });
  root.ownerDocument.addEventListener("keydown", event => {
    if (event.key !== "Escape" || event.defaultPrevented || window.dragging) return;
    if (hook.openGamePanel) {
      event.preventDefault();
      closeGamePanel(hook, true);
    } else {
      hook.pushEvent("cancel_wait_selection", {});
    }
  }, {signal: hook.pressListeners.signal});
  syncGameWall(hook);
  updateGamePanels(hook);
}

Hooks.ClickListener = {
  mounted() {
    addCancellableClickListeners.bind(this)();
    if (this.el.classList.contains("felt-game")) mountGamePanels(this);
  },
  updated() {
    if (this.el.classList.contains("felt-game")) {
      if (this.openGamePanel === undefined) mountGamePanels(this);
      else {
        syncGameWall(this);
        updateGamePanels(this);
      }
    }
    // sync dora animations
    document.querySelectorAll("div.tile.dora").forEach(tile => {
      for (const anim of tile.getAnimations({subtree: true}))
        if (anim.animationName === "doraShine")
          anim.startTime = 0;
    });
  },
  disconnected() {
    this.interruptPress();
  },
  destroyed() {
    this.pressListeners.abort();
    window.mouseDownElement = null;
  },
};


import Delta from "quill-delta";
import { v4 as uuidv4 } from "uuid";
window.client_doc = new Delta().insert("");
window.client_deltas = [];
window.client_delta_uuids = [];
window.server_doc = new Delta().insert("");
window.server_version = -1;
window.textarea_initialized = false;
window.safe_diff = async (from, to) => {
  return new Promise((resolve, reject) => {
    const worker = new Worker("/assets/js/safe_diff_worker.js");
    const timeout = setTimeout(() => {
      worker.terminate();
      resolve(to.concat(from.diff(new Delta())));
    }, 500);
    worker.onmessage = (e) => {
      clearTimeout(timeout);
      worker.terminate();
      resolve(new Delta(e.data.result));
    };
    worker.onerror = (e) => {
      clearTimeout(timeout);
      worker.terminate();
      console.log(e);
      // delete and reinsert everything
      resolve(to.concat(from.diff(new Delta())));
    };
    worker.postMessage({ from, to });
  });
};
Hooks.CollaborativeTextarea = {
  mounted() {
    this.el.value = "";
    var debounced = (fun) => (...args) => {
      window.clearTimeout(window.delta_debounce);
      window.delta_debounce = window.setTimeout(() => fun.apply(this, args), 50);
    };
    async function update(no_poll) {
      var old_client_doc = window.client_doc;
      var new_client_doc = new Delta().insert(this.el.value);
      var client_delta = await safe_diff(window.client_doc, new_client_doc);
      if (get_contents(window.client_doc) != get_contents(old_client_doc)) {
        // console.log("updated while we were calculating the diff");
        return;
      }
      // console.log("sending", JSON.stringify(window.client_doc), "=>", JSON.stringify(new_client_doc), "=", JSON.stringify(client_delta));
      window.client_doc = new_client_doc;
      var uuid = uuidv4();
      if (client_delta.ops.length > 0) {
        window.client_deltas.push(client_delta);
        window.client_delta_uuids.push(uuid);
        var params = {"version": window.server_version, "uuids": window.client_delta_uuids, "deltas": window.client_deltas.map(delta => delta["ops"])};
        this.pushEventTo(this.el.getAttribute("phx-target"), "push_delta", params);
      } else {
        if (!no_poll) this.pushEventTo(this.el.getAttribute("phx-target"), "poll_deltas", {"version": window.server_version});
      }
    }
    this.el.addEventListener('focus', () => debounced(update).bind(this)(false));
    this.el.addEventListener('blur', () => debounced(update).bind(this)(false));
    this.el.addEventListener('keyup', (e) => {
      debounced(update).bind(this)(false);
    });

    function get_contents(delta) {
      if (delta.ops.length > 0) return delta.ops[0]["insert"] || "";
      else return "";
    }

    async function write({from_version, version, uuids, deltas}) {
      var same_version = window.server_version == from_version;
      var initial_contents = this.el.value;
      // console.log(`Received update ${from_version}=>${version}: ${JSON.stringify(server_deltas)}`);
      
      // check if it's a full reload
      var full_reload = from_version < 0;
      if (full_reload) {
        same_version = true;
        window.server_doc = new Delta().insert("");
        window.server_version = from_version;
        // console.log("initialized", JSON.stringify(uuids), JSON.stringify(deltas));
      }

      var server_deltas = deltas.map(delta => new Delta(delta));
      var server_delta = server_deltas.reduce((acc, delta) => acc.compose(delta), new Delta());
      if (same_version) { // TODO just drop initial deltas if we're a newer version
        if (window.textarea_initialized) {
          await update.bind(this)(true); // add current delta, if there is one, to window.client_deltas
        }
        // take only client deltas that are not accounted for by the server delta
        var flattened_uuids = uuids.flat();
        var client_delta_uuids = window.client_delta_uuids.filter(uuid => !flattened_uuids.includes(uuid));
        var client_deltas = window.client_deltas.filter((delta, i) => !flattened_uuids.includes(window.client_delta_uuids[i]));
        var client_delta = client_deltas.reduce((acc, delta) => acc.compose(delta), new Delta());
        // store diff between client and server doc (for cursor calculation later)
        var undo = await safe_diff(window.client_doc, window.server_doc);
        var redo = undo.invert(window.client_doc);

        if (this.el.value != initial_contents) {
          // console.log("updated while we were calculating diffs");
          return;
        }

        // only then do we register this update to the server doc
        window.server_version = version;
        window.server_doc = window.server_doc.compose(server_delta);
        // set textarea to client doc contents
        window.client_doc = window.server_doc.compose(client_delta);
        // console.log("writing", initial_contents, "=>", get_contents(window.client_doc));
        this.el.value = get_contents(window.client_doc);
        // calculate new cursor position
        var server_only_deltas = server_deltas.filter((delta, i) => uuids[i].every(uuid => !window.client_delta_uuids.includes(uuid)));
        var server_only_delta = server_only_deltas.reduce((acc, delta) => acc.compose(delta), new Delta());
        this.el.selectionStart = undo.compose(server_only_delta).compose(redo).transformPosition(this.el.selectionStart);
        this.el.selectionEnd = undo.compose(server_only_delta).compose(redo).transformPosition(this.el.selectionEnd);
        // update client deltas to be all unaccounted-for client deltas
        window.client_deltas = client_deltas;
        window.client_delta_uuids = client_delta_uuids;
      } else {
        // console.log(`Rejecting update ${from_version}=>${version} since our version is ${window.server_version}`);
      }
      // finally mark textarea as initialized if we started from a full reload
      if (full_reload) {
        window.textarea_initialized = true;
      }
    }
    this.handleEvent("apply-delta", debounced(write).bind(this));
    this.handleEvent("left-page", () => {
      // leaving room page, reset js state
      console.log("left page");
      window.textarea_initialized = false;
    });
  }
}

window.addEventListener("phx:play-sound", e => {
  const audio = new Audio(e.detail.path);
  audio.play();
});
window.addEventListener("phx:copy-log", async e => {
  if (navigator.clipboard) {
    try {
      await navigator.clipboard.writeText(e.detail.log);
      return;
    } catch {
      // LAN HTTP and browsers without clipboard permission can use manual copy.
    }
  }
  const output = document.querySelector("#game-tools-menu:not([hidden]) [data-game-log-copy]");
  if (!output) return;
  output.value = e.detail.log;
  output.hidden = false;
  output.focus({preventScroll: true});
  output.select();
});
Hooks.ImportModsButton = {
  mounted() {
    this.el.addEventListener("click", async e => {
      const mods = await navigator.clipboard.readText();
      this.pushEvent("import_mods", {mods: mods});
    });
  }
}
Hooks.RoomCreationMods = RoomCreationMods;
Hooks.RoomModPreferences = RoomModPreferences;
window.addEventListener("phx:export-mods", e => {
  navigator.clipboard.writeText(e.detail.mods);
});

// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import "phoenix_html"
// Establish Phoenix Socket and LiveView configuration.
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"

let csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
let liveSocket = new LiveSocket("/live", Socket, {
  // longPollFallbackMs: 2500,
  params: () => ({_csrf_token: csrfToken, preferences: readLanPreferences()}),
  localStorage: liveViewStorage("localStorage"),
  sessionStorage: liveViewStorage("sessionStorage"),
  hooks: Hooks
})

// connect if there are any LiveViews on the page
liveSocket.connect()

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
// window.liveSocket = liveSocket

