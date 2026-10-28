// Sideboard bridge, injected into artifacts when they are served and never
// stored. It runs inside a sandboxed iframe with an opaque origin, so it can
// only talk to the app through postMessage.
(function (APP_ORIGIN) {
  "use strict";
  var app = window.parent;
  if (!app || app === window) return;

  function post(message) {
    message.sideboard = 1;
    app.postMessage(message, APP_ORIGIN);
  }

  window.addEventListener("message", function (event) {
    if (event.source !== app || event.origin !== APP_ORIGIN) return;
    var data = event.data || {};
    if (data.type === "scroll_to") window.scrollTo(0, Number(data.y) || 0);
  });

  var scrollTimer;
  window.addEventListener("scroll", function () {
    clearTimeout(scrollTimer);
    scrollTimer = setTimeout(function () {
      post({ type: "scroll", y: window.scrollY });
    }, 150);
  }, { passive: true });

  // Plain links would navigate the frame away from the artifact; open them
  // in a new tab instead. In-page anchors keep working.
  document.addEventListener("click", function (event) {
    var link = event.target.closest && event.target.closest("a[href]");
    if (!link || link.target || link.getAttribute("href").charAt(0) === "#") return;
    link.target = "_blank";
    link.rel = "noopener noreferrer";
  }, true);

  post({ type: "ready" });
})(__APP_ORIGIN__);
