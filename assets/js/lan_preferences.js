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

export function readLanPreferences(storage) {
  const prefs = Object.fromEntries(names.map(name => [name, storage.getItem(key(name))]));
  try {
    const settings = JSON.parse(storage.getItem("ra_client_settings_v1"));
    for (const field of ["tile_back_color", "tablecloth_color", "tablecloth_color_2"]) {
      prefs[field] = settings?.[field] ?? null;
    }
  } catch {
    // A malformed color preference should not reset the other settings.
  }
  return prefs;
}

const savedModsKey = ruleset => key("mods:" + ruleset);

export function readSavedMods(ruleset) {
  try {
    return localStorage.getItem(savedModsKey(ruleset));
  } catch {
    return null;
  }
}

export const RoomCreationMods = {
  mounted() {
    this.el.addEventListener("submit", ({submitter}) => {
      const {ruleset, saved_mods} = this.el.elements;
      saved_mods.value = submitter?.name === "play" && !this.el.hasAttribute("data-join-room")
        ? readSavedMods(ruleset.value) ?? "" : "";
    });
  },
};

export const RoomModPreferences = {
  mounted() {
    const status = this.el.querySelector("[role=status]");
    const updateSavedMods = mods => {
      const {ruleset, savedLabel, clearedLabel, storageError} = this.el.dataset;
      try {
        if (mods === null) localStorage.removeItem(savedModsKey(ruleset));
        else localStorage.setItem(savedModsKey(ruleset), JSON.stringify(mods));
        status.textContent = mods === null ? clearedLabel : savedLabel;
      } catch {
        status.textContent = storageError;
      }
    };

    this.el.addEventListener("click", event => {
      switch (event.target.closest("[data-mod-preference]")?.dataset.modPreference) {
        case "save":
          this.pushEvent("export_mods", {local: true}, ({mods}) => updateSavedMods(mods));
          break;
        case "load": {
          const {ruleset, noSavedLabel, loadError} = this.el.dataset;
          const mods = readSavedMods(ruleset);
          if (mods === null) status.textContent = noSavedLabel;
          else this.pushEvent("import_mods", {mods}, ({ok}) => {
            status.textContent = ok ? "" : loadError;
          });
          break;
        }
        case "clear":
          updateSavedMods(null);
          break;
      }
    });
  },
};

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
