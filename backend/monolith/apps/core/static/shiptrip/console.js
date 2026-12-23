/* The staff console: whole-row and whole-card activation.
 *
 * One delegated listener for every list in the console. There is deliberately
 * no per-page script and no per-row handler: a queue can hold fifty rows, and
 * fifty listeners to do one thing is fifty chances for one page to drift from
 * the others.
 *
 * The contract is two attributes, both emitted by the server:
 *
 *   [data-row-link]      the element that stands for one record — a table row,
 *                        or a card. It is not a link and has no role of its
 *                        own; it is a surface.
 *   [data-row-primary]   the real anchor inside it, which is the actual
 *                        navigation. It keeps its href, its focusability, its
 *                        accessible name and its context menu.
 *
 * That split is the whole accessibility story. Nothing here is required for a
 * keyboard or a screen reader to reach or open a record: Tab still lands on
 * the anchor and Enter still follows it, with or without this file. What the
 * script adds is only the pointer surface over the rest of the row, which is
 * exactly the affordance a mouse user was missing.
 *
 * What must never happen, and what each guard below is for:
 *   - a checkbox, button, menu or secondary link swallowed by the row;
 *   - a navigation fired by finishing a text selection;
 *   - two navigations from one click;
 *   - a modifier click that no longer opens a new tab or window.
 */
(function () {
  "use strict";

  // Anything that has its own meaning when clicked. `label` is here because a
  // click on a label is a click on its control; `summary` because it toggles a
  // disclosure; `[data-row-primary]` because the anchor navigates on its own
  // and must not be handled twice.
  var NESTED = "a, button, input, select, textarea, label, summary, option, " +
    "[role='button'], [role='link'], [role='checkbox'], [contenteditable='true']";

  function closest(node, selector) {
    if (!node) return null;
    // A click can land on a text node in some engines.
    var element = node.nodeType === 1 ? node : node.parentElement;
    return element && element.closest ? element.closest(selector) : null;
  }

  function target(event) {
    var row = closest(event.target, "[data-row-link]");
    if (!row) return null;
    // A nested control owns its own click, including the primary anchor, which
    // the browser is already following.
    if (closest(event.target, NESTED)) return null;
    var link = row.querySelector("[data-row-primary]");
    if (!link || !link.getAttribute("href")) return null;
    return link;
  }

  // A drag that ends inside the row is someone copying a reference, not
  // someone opening the record.
  function selecting() {
    var selection = window.getSelection && window.getSelection();
    return !!selection && !selection.isCollapsed && String(selection).trim() !== "";
  }

  document.addEventListener("click", function (event) {
    if (event.defaultPrevented || event.button !== 0) return;
    // Shift and Alt are the browser's: new window, and download.
    if (event.shiftKey || event.altKey) return;
    var link = target(event);
    if (!link || selecting()) return;
    event.preventDefault();
    if (event.ctrlKey || event.metaKey) {
      window.open(link.href, "_blank", "noopener");
    } else {
      window.location.assign(link.href);
    }
  });

  // Middle-click opens a row in a background tab, the way it opens a link.
  document.addEventListener("auxclick", function (event) {
    if (event.defaultPrevented || event.button !== 1) return;
    var link = target(event);
    if (!link) return;
    event.preventDefault();
    window.open(link.href, "_blank", "noopener");
  });
})();

// Make horizontally scrolling tables reachable by keyboard only while needed.
(function () {
  var regions = Array.from(document.querySelectorAll(".box:not([tabindex])"));
  if (!regions.length) return;
  var owned = new WeakMap();
  function sync(region) {
    var overflow = /^(auto|scroll)$/.test(window.getComputedStyle(region).overflowX) &&
      region.scrollWidth > region.clientWidth + 1;
    if (overflow && !owned.has(region)) {
      var added = [];
      function add(name, value) {
        if (!region.hasAttribute(name)) {
          region.setAttribute(name, value);
          added.push(name);
        }
      }
      var context = region.closest("section, form");
      var heading = context && context.querySelector("h2, h3");
      var column = region.querySelector("thead th");
      var page = region.closest("main");
      var title = page && page.querySelector("h1");
      add("tabindex", "0");
      add("role", "region");
      if (!region.hasAttribute("aria-labelledby")) {
        add("aria-label", (context && context.getAttribute("aria-label")) ||
          (heading && heading.textContent.trim()) ||
          (column && column.textContent.trim() + " results") ||
          (title && title.textContent.trim()) || "Results");
      }
      owned.set(region, added);
    } else if (!overflow && owned.has(region)) {
      owned.get(region).forEach(function (name) { region.removeAttribute(name); });
      owned.delete(region);
    }
  }
  function refresh() { regions.forEach(sync); }
  refresh();
  if (window.ResizeObserver) {
    var observer = new ResizeObserver(refresh);
    regions.forEach(function (region) {
      observer.observe(region);
      var table = region.querySelector("table");
      if (table) observer.observe(table);
    });
  } else {
    window.addEventListener("resize", refresh);
    document.addEventListener("toggle", refresh, true);
  }
})();

// A page is complete without this: the account menu, the theme, copy, and one question.
(function () {
  "use strict";
  var root = document.documentElement;

  // On a phone the search and filters of a list start closed.
  if (window.matchMedia("(max-width: 899px)").matches) {
    document.querySelectorAll("details.fold").forEach(function (fold) { fold.open = false; });
  }

  // A question over the page: the page behind is inert, Escape leaves it.
  var ask = document.querySelector("[data-ask]");
  if (ask) {
    document.querySelectorAll(".frame, .small-bar, .env-band").forEach(function (part) {
      part.inert = true;
    });
    var first = ask.querySelector(".wrong .in") || ask.querySelector("h2");
    if (first) first.focus();
    document.addEventListener("keydown", function (event) {
      var cancel = ask.querySelector("[data-cancel]");
      if (event.key === "Escape" && cancel) window.location.assign(cancel.href);
    });
  }

  function said(words) {
    var note = document.createElement("div");
    note.className = "copied";
    note.setAttribute("role", "status");
    document.body.appendChild(note);
    note.textContent = words;
    setTimeout(function () { note.remove(); }, 1800);
  }

  document.addEventListener("click", function (event) {
    var copy = event.target.closest("[data-copy]");
    if (copy && navigator.clipboard) {
      navigator.clipboard.writeText(copy.getAttribute("data-copy")).then(
        function () { said("Copied"); },
        function () { said("Not copied. Select the text and copy it."); }
      );
    }
    if (event.target.closest("[data-theme-toggle]")) {
      var theme = root.getAttribute("data-theme") === "dark" ? "light" : "dark";
      root.setAttribute("data-theme", theme);
      // The key and values Django's own admin pages read.
      try { localStorage.setItem("theme", theme); } catch (error) { /* private window */ }
    }
    document.querySelectorAll("details.me[open]").forEach(function (menu) {
      if (!menu.contains(event.target)) menu.open = false;
    });
  });
})();
