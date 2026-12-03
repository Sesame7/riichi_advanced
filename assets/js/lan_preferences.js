const names = ["nickname", "lang", "ruleset"];
const key = name => "riichi_advanced:" + name;

export function liveViewStorage(name) {
  try {
    const storage = window[name];
    storage.setItem(key("probe"), "");
    storage.removeItem(key("probe"));
    return storage;
  } catch {
    const memory = new Map();
    return {
      getItem: name => memory.get(name) ?? null,
      setItem: (name, value) => memory.set(name, String(value)),
      removeItem: name => memory.delete(name)
    };
  }
}

export function readLanPreferences() {
  try {
    return Object.fromEntries(names.map(name => [name, localStorage.getItem(key(name))]));
  } catch {
    return {};
  }
}

function rememberPreference({target, type}) {
  if (!target.matches?.("[data-remember-preference]") || !names.includes(target.name)) return;
  if ((type === "input") !== (target.name === "nickname")) return;
  try {
    localStorage.setItem(key(target.name), target.value);
  } catch {
    // The form and LiveView navigation also work without local storage.
  }
}

document.addEventListener("input", rememberPreference, true);
document.addEventListener("change", rememberPreference, true);

export const CopyRoomInvite = {
  mounted() {
    const button = this.el.querySelector("button");
    const output = this.el.querySelector("input");
    const status = this.el.querySelector("[role=status]");

    button.addEventListener("click", async () => {
      const url = new URL(this.el.dataset.invitePath, location.origin).href;
      clearTimeout(this.copiedTimer);
      status.textContent = "";
      output.hidden = true;

      try {
        await navigator.clipboard.writeText(url);
      } catch {
        output.value = url;
        output.hidden = false;
        output.focus({preventScroll: true});
        output.select();

        // The Clipboard API is generally unavailable on LAN HTTP.
        if (!document.execCommand?.("copy")) return;
        button.focus({preventScroll: true});
        output.hidden = true;
      }

      status.textContent = this.el.dataset.copiedLabel;
      this.copiedTimer = setTimeout(() => { status.textContent = ""; }, 3000);
    });
  },
  destroyed() {
    clearTimeout(this.copiedTimer);
  },
};
