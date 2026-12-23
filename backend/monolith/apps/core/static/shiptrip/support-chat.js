/* One Wassla Support chat.
 *
 * The page is complete without this file. It adds: the chat card as tall as the
 * window and opened at its newest message, the phone keyboard kept clear, a
 * photo that does not load said in words, and the news that the chat moved
 * (read only, every 10 seconds while the page is visible; reading marks nothing).
 */
(function () {
  "use strict";
  var page = document.querySelector(".msg-page");
  if (!page) return;
  var chat = page.querySelector(".msg");
  var talk = chat.querySelector(".msg-talk");
  var box = chat.querySelector("textarea[name=body]");
  var file = chat.querySelector("input[type=file][name=photo]");
  var phone = window.matchMedia("(max-width:899px)");
  var root = document.documentElement;
  var draftKey = "support-draft:" + location.pathname;

  document.body.classList.add("msg-on");

  function fit() {
    root.style.setProperty(
      "--chat-top",
      Math.round(chat.parentNode.getBoundingClientRect().top + window.scrollY) + "px"
    );
    document.body.classList.add("msg-fit");
    talk.tabIndex = phone.matches ? -1 : 0;
  }

  function newest() {
    if (!phone.matches) talk.scrollTop = talk.scrollHeight;
    else if (!location.hash) window.scrollTo(0, document.body.scrollHeight);
  }

  fit();
  window.addEventListener("resize", fit);
  window.addEventListener("load", newest);
  newest();

  // What a phone keyboard covers, so the name, the deadline and the reply box stay in view.
  var view = window.visualViewport;
  if (view) {
    ["resize", "scroll"].forEach(function (name) {
      view.addEventListener(name, function () {
        if (!phone.matches || view.scale > 1.01) return;
        root.style.setProperty("--vt", Math.max(0, view.offsetTop) + "px");
        root.style.setProperty(
          "--kb",
          Math.max(0, window.innerHeight - view.height - view.offsetTop) + "px"
        );
      });
    });
  }

  if (box && !(window.CSS && CSS.supports("field-sizing", "content"))) {
    var grow = function () {
      box.style.height = "auto";
      box.style.height = Math.min(174, box.scrollHeight + 2) + "px";
    };
    box.addEventListener("input", grow);
    grow();
  }

  // The photo control: the Photo button shows the chosen name; a file the server
  // would refuse for its size is refused here, so the typed words stay.
  if (file) {
    var label = chat.querySelector("label[for=" + file.id + "] [data-file-name]");
    var refused = chat.querySelector("[data-photo-refused]");
    file.classList.add("tucked");
    file.addEventListener("change", function () {
      var chosen = file.files && file.files[0];
      var tooBig = !!chosen && chosen.size > Number(file.dataset.max);
      if (tooBig) file.value = "";
      refused.hidden = !tooBig;
      label.textContent = chosen && !tooBig ? chosen.name : "Photo";
    });
  }

  // A photo that does not load says so, and can be asked for again.
  talk.querySelectorAll("img[data-photo]").forEach(function (image) {
    var link = image.parentNode;
    var note = link.nextElementSibling;
    var source = image.getAttribute("src");
    var tries = 0;
    function failed() { link.hidden = true; note.hidden = false; }
    image.addEventListener("error", failed);
    if (image.complete && !image.naturalWidth) failed();
    note.querySelector("[data-retry]").addEventListener("click", function () {
      tries += 1;
      link.hidden = false;
      note.hidden = true;
      image.src = source + "?again=" + tries;
    });
  });

  document.addEventListener("click", function (event) {
    page.querySelectorAll(".msg-head details[open]").forEach(function (menu) {
      if (!menu.contains(event.target) && !menu.querySelector(".msg-notewrite[open]")) {
        menu.open = false;
      }
    });
  });

  // A question opened on the page takes the focus, and Escape leaves it.
  function asked() {
    var open = document.querySelector(".over.later:target h2");
    if (open) open.focus();
  }
  window.addEventListener("hashchange", asked);
  asked();
  document.addEventListener("keydown", function (event) {
    if (event.key === "Escape" && document.querySelector(".over.later:target")) {
      location.hash = "reply";
    }
  });

  // --- the chat moved ------------------------------------------------------

  var news = page.querySelector("[data-news]");
  var last = page.dataset.lastMessageId;
  var timer = null;

  try {
    var draft = sessionStorage.getItem(draftKey);
    if (draft !== null) {
      sessionStorage.removeItem(draftKey);
      if (box && !box.value) box.value = draft;
    }
  } catch (error) { /* private window */ }

  function busy() {
    return (box && box.value.trim() !== "") ||
      (file && file.value !== "") ||
      !!page.querySelector(".msg-notewrite[open]") ||
      !!document.querySelector(".over.later:target");
  }

  function show(words, signedOut) {
    window.clearInterval(timer);
    news.querySelector("[data-news-words]").textContent = words;
    var said = news.querySelector("p");
    if (signedOut) said.textContent = "Copy your words, then sign in again.";
    else if (file && file.value) said.textContent = "Your words are kept. Choose the photo again.";
    news.hidden = false;
  }

  news.querySelector("[data-news-show]").addEventListener("click", function () {
    try {
      if (box && box.value) sessionStorage.setItem(draftKey, box.value);
    } catch (error) { /* private window */ }
    location.assign(page.dataset.chatUrl);
  });

  function moved(data) {
    return data.messages.length > 0 ||
      (data.state || "") !== page.dataset.state ||
      data.assignee !== page.dataset.assignee;
  }

  function poll() {
    if (document.visibilityState !== "visible") return;
    fetch(page.dataset.pollUrl + "?after=" + encodeURIComponent(last), {
      headers: { Accept: "application/json" },
      cache: "no-store",
      redirect: "manual"
    }).then(function (response) {
      // A redirect to sign-in or a refusal: the session ended.
      if (response.type === "opaqueredirect" || response.status === 403) {
        show("You are signed out", true);
        return null;
      }
      return response.ok ? response.json() : null;
    }).then(function (data) {
      if (!data || !moved(data)) return;
      if (!busy()) {
        location.assign(page.dataset.chatUrl);
        return;
      }
      var wrote = data.messages.some(function (message) { return !message.from_staff; });
      show(wrote ? page.dataset.member + " just wrote" : "This chat changed");
    }).catch(function () { /* offline: the next turn tries again */ });
  }

  timer = window.setInterval(poll, 10000);
})();
