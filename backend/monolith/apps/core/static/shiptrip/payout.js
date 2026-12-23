/* The payout pages of the staff console: the one payout paid by hand and the payout
 * method review.
 *
 * Loaded by those templates and nothing else, because everything here is about their
 * three problems: a number that must be copied rather than retyped, a bank document
 * that must be looked at without being left on the page, and a set of financial
 * commands that must not be sent twice.
 *
 * The page works with this file absent: "View proof" is a real link to an
 * authenticated address, the revealed panel stays until the operator leaves, and the
 * values beside each copy button are selectable text.
 *
 * Nothing here ever handles a value: copy reads the text the operator is already
 * looking at, writes it to the clipboard and says "Copied". No account number is
 * written into a message, a URL, a data attribute, an event or the console.
 */
(function () {
  "use strict";

  var HIDE_NOTICE = "Hidden again. Give a reason to see it once more.";

  function announce(text) {
    var status = document.getElementById("st-copy-status");
    if (status) status.textContent = text;
  }

  /* ---------------------------------------------------------------- copy --
   * `navigator.clipboard` needs a secure context, which the console always is in
   * deployment and is not when someone runs the app over plain http on a LAN
   * address. The fallback is the old selection trick, so a person never has to
   * retype an account number. */
  function legacyCopy(text) {
    var field = document.createElement("textarea");
    field.value = text;
    field.setAttribute("readonly", "readonly");
    field.style.position = "fixed";
    field.style.top = "-1000px";
    field.style.opacity = "0";
    document.body.appendChild(field);
    field.select();
    var ok = false;
    try {
      ok = document.execCommand("copy");
    } catch (error) {
      ok = false;
    }
    // Clear the value before the node leaves, so the copied string does not sit in
    // a detached element waiting for garbage collection.
    field.value = "";
    document.body.removeChild(field);
    return ok;
  }

  function confirmOn(button, label, ok) {
    var words = button.querySelector("span") || button;
    var original = button.getAttribute("data-copy-original") || words.textContent;
    button.setAttribute("data-copy-original", original);
    words.textContent = ok ? "Copied" : "Press Ctrl+C";
    // The announcement names the field, never its value.
    announce(ok ? "Copied the " + label + "." : "Could not copy the " + label + " automatically. Select it and press Ctrl+C.");
    window.setTimeout(function () {
      words.textContent = original;
    }, 2200);
  }

  function copyFrom(button) {
    var source = document.getElementById(button.getAttribute("data-copy-from"));
    if (!source) return;
    var label = button.getAttribute("data-copy-label") || "value";
    // The characters on screen, digit for digit. `data-copy-exact` is the one
    // exception, carried by the amount: it is shown grouped so a person can check
    // it by eye and copied as bare digits, because a bank's amount field rejects a
    // thousands separator.
    var text = (source.getAttribute("data-copy-exact") || source.textContent).trim();
    if (!text) return;
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(
        function () {
          confirmOn(button, label, true);
        },
        function () {
          confirmOn(button, label, legacyCopy(text));
        }
      );
      return;
    }
    confirmOn(button, label, legacyCopy(text));
  }

  /* ------------------------------------------------------------- reveal --
   * The server never renders these values on a GET and marks the response
   * no-store. This handles the other way a bank account gets read by the wrong
   * person: an operator walking away from an unlocked screen. */
  function armAutoHide(panel) {
    var seconds = parseInt(panel.getAttribute("data-hide-after"), 10);
    if (!seconds || seconds < 0) return;
    var note = panel.querySelector("[data-reveal-countdown]");
    var end = Date.now() + seconds * 1000;
    var timer = window.setInterval(function () {
      var left = Math.ceil((end - Date.now()) / 1000);
      if (left > 0) {
        if (note) note.textContent = "Hidden again in " + Math.floor(left / 60) + ":" + ("0" + (left % 60)).slice(-2);
        return;
      }
      window.clearInterval(timer);
      var list = panel.querySelector("ul, dl");
      if (list) list.remove();
      if (note) note.textContent = HIDE_NOTICE;
    }, 1000);
  }

  /* ----------------------------------------------------------- evidence --
   * A lightbox rather than a tab, because comparing a cheque against the masked
   * account is the entire task. The image address is set only when the dialog
   * opens, so loading this page never fetches a document, and it is cleared on
   * close so the image is not still in the page behind whatever comes next. */
  function openEvidence(link) {
    var dialog = document.getElementById("st-evidence-dialog");
    var image = document.getElementById("st-evidence-image");
    if (!dialog || !image || !dialog.showModal) return false;
    var title = link.getAttribute("data-evidence-title") || "Evidence";
    document.getElementById("st-evidence-dialog-title").textContent = title;
    image.alt = title;
    image.removeAttribute("src");
    image.setAttribute("referrerpolicy", "no-referrer");
    image.src = link.href;
    dialog.showModal();
    return true;
  }

  function closeEvidence() {
    var dialog = document.getElementById("st-evidence-dialog");
    var image = document.getElementById("st-evidence-image");
    if (image) image.removeAttribute("src");
    if (dialog && dialog.open) dialog.close();
  }

  /* -------------------------------------------------------- double submit --
   * Two clicks on "Save the receipt" is a person being unsure, not a person
   * meaning it twice. The backend is idempotent and holds the real guarantee;
   * this removes the second request so the operator never sees a refusal caused
   * by their own first click.
   *
   * The submitter's name and value are re-added as a hidden input before anything
   * is disabled: these forms carry their command in a button's value, and a
   * disabled button contributes nothing to the submission. */
  function guard(form, submitter) {
    if (form.hasAttribute("data-submitting")) return;
    form.setAttribute("data-submitting", "");
    if (submitter && submitter.name) {
      var relay = document.createElement("input");
      relay.type = "hidden";
      relay.name = submitter.name;
      relay.value = submitter.value;
      form.appendChild(relay);
    }
    var buttons = form.querySelectorAll("button, input[type='submit']");
    for (var i = 0; i < buttons.length; i++) buttons[i].disabled = true;
    if (submitter) submitter.setAttribute("aria-busy", "true");
  }

  document.addEventListener("click", function (event) {
    var copy = event.target.closest && event.target.closest("[data-copy-from]");
    if (copy) {
      event.preventDefault();
      copyFrom(copy);
      return;
    }
    if (event.target.closest && event.target.closest("[data-evidence-close]")) {
      event.preventDefault();
      closeEvidence();
      return;
    }
    var link = event.target.closest && event.target.closest("[data-evidence]");
    if (link) {
      // Modifier clicks stay the browser's: someone deliberately asking for a new
      // tab gets a new tab.
      if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
      if (openEvidence(link)) event.preventDefault();
    }
  });

  document.addEventListener("submit", function (event) {
    var form = event.target;
    if (form && form.hasAttribute && form.hasAttribute("data-once")) {
      guard(form, event.submitter);
    }
  });

  // Escape dismisses a modal dialog without running the close button's handler, so
  // the image is cleared from the dialog closing rather than from the button.
  //
  // Two listeners for one job, deliberately. `close` is the event that means this,
  // but it is queued as a task and at least one Chromium build drops it for a
  // programmatic `close()`. The attribute observer cannot be dropped, because
  // `open` is removed synchronously by every close path there is.
  var dialog = document.getElementById("st-evidence-dialog");
  if (dialog) {
    var forget = function () {
      var image = document.getElementById("st-evidence-image");
      if (image) image.removeAttribute("src");
    };
    dialog.addEventListener("close", forget);
    if (window.MutationObserver) {
      new window.MutationObserver(function () {
        if (!dialog.hasAttribute("open")) forget();
      }).observe(dialog, { attributes: true, attributeFilter: ["open"] });
    }
  }

  var panels = document.querySelectorAll("[data-reveal-panel]");
  for (var i = 0; i < panels.length; i++) armAutoHide(panels[i]);
})();
