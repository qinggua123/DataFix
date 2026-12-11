/* 中英对照切换：zh / en / both。默认 both，选择写入 localStorage。 */
(() => {
  "use strict";
  const KEY = "datafix-lang";
  const modes = ["zh", "en", "both"];
  const root = document.documentElement;
  const buttons = Array.from(document.querySelectorAll("[data-set-lang]"));

  function apply(mode, persist) {
    if (!modes.includes(mode)) mode = "both";
    root.dataset.lang = mode;
    buttons.forEach((button) => {
      button.setAttribute("aria-pressed", String(button.dataset.setLang === mode));
    });
    if (persist) {
      try {
        localStorage.setItem(KEY, mode);
      } catch {
        /* 隐私模式：忽略 */
      }
    }
  }

  let saved = null;
  try {
    saved = localStorage.getItem(KEY);
  } catch {
    /* 忽略 */
  }
  apply(saved && modes.includes(saved) ? saved : "both", false);

  buttons.forEach((button) => {
    button.addEventListener("click", () => apply(button.dataset.setLang, true));
  });
})();
