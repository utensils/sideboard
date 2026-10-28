// Sideboard bridge, injected into artifacts when they are served and never
// stored. It runs inside a sandboxed iframe with an opaque origin, so it can
// only talk to the app through postMessage.
//
// In view mode it reports scrolling and text selections (for comment
// anchors) and highlights anchored comments. In edit mode it is the only
// script allowed to run: it makes the body editable and, when asked, sends
// back the edited document, signed with the frame's secret.
(function (CONFIG) {
  "use strict";
  var APP_ORIGIN = CONFIG.origin;
  var EDITING = CONFIG.mode === "edit";
  var app = window.parent;
  if (!app || app === window) return;

  function post(message) {
    message.sideboard = 1;
    if (CONFIG.secret) message.secret = CONFIG.secret;
    app.postMessage(message, APP_ORIGIN);
  }

  function onReady(fn) {
    if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", fn);
    else fn();
  }

  window.addEventListener("message", function (event) {
    if (event.source !== app || event.origin !== APP_ORIGIN) return;
    var data = event.data || {};
    if (data.type === "scroll_to") window.scrollTo(0, Number(data.y) || 0);
    else if (data.type === "serialize" && EDITING) post({ type: "html", html: serialize() });
    else if (data.type === "highlight" && !EDITING) highlight(data.anchors || [], data.active);
  });

  var scrollTimer;
  window.addEventListener("scroll", function () {
    clearTimeout(scrollTimer);
    scrollTimer = setTimeout(function () {
      post({ type: "scroll", y: window.scrollY });
    }, 150);
  }, { passive: true });

  // Plain links would navigate the frame away from the artifact; open them
  // in a new tab instead. In-page anchors keep working. While editing,
  // clicks only place the cursor.
  document.addEventListener("click", function (event) {
    var link = event.target.closest && event.target.closest("a[href]");
    if (!link) return;
    if (EDITING) { event.preventDefault(); return; }
    if (link.target || link.getAttribute("href").charAt(0) === "#") return;
    link.target = "_blank";
    link.rel = "noopener noreferrer";
  }, true);

  // ---- Editing -------------------------------------------------------------

  var hadEditable = null;

  function startEditing() {
    var body = document.body;
    if (!body) return;
    hadEditable = body.getAttribute("contenteditable");
    body.setAttribute("contenteditable", "true");
    var dirty = false;
    body.addEventListener("input", function () {
      if (dirty) return;
      dirty = true;
      post({ type: "dirty" });
    });
  }

  // The document as markup, without anything the bridge added.
  function serialize() {
    var root = document.documentElement.cloneNode(true);
    var own = root.querySelectorAll("[data-sideboard-bridge]");
    for (var i = 0; i < own.length; i++) own[i].parentNode.removeChild(own[i]);
    var body = root.querySelector("body");
    if (body) {
      if (hadEditable === null) body.removeAttribute("contenteditable");
      else body.setAttribute("contenteditable", hadEditable);
    }
    return doctype() + root.outerHTML;
  }

  function doctype() {
    var dt = document.doctype;
    if (!dt) return "";
    var ids = dt.publicId ? ' PUBLIC "' + dt.publicId + '"' : dt.systemId ? " SYSTEM" : "";
    if (dt.systemId) ids += ' "' + dt.systemId + '"';
    return "<!DOCTYPE " + dt.name + ids + ">\n";
  }

  // ---- Comment anchors -------------------------------------------------------

  // A short, stable-ish path to an element: an id if it has a unique one,
  // else tag:nth-of-type steps up from the nearest such ancestor or <body>.
  function cssPath(el) {
    var steps = [];
    while (el && el.nodeType === 1 && el !== document.body && el !== document.documentElement) {
      if (el.id && document.querySelectorAll("#" + CSS.escape(el.id)).length === 1) {
        steps.unshift("#" + CSS.escape(el.id));
        return steps.join(" > ");
      }
      var tag = el.localName, n = 1, sib = el;
      while ((sib = sib.previousElementSibling)) if (sib.localName === tag) n++;
      steps.unshift(tag + ":nth-of-type(" + n + ")");
      el = el.parentElement;
    }
    steps.unshift("body");
    return steps.join(" > ");
  }

  function selectionAnchor() {
    var sel = window.getSelection();
    if (!sel || sel.isCollapsed || sel.rangeCount === 0) return null;
    var range = sel.getRangeAt(0);
    var quote = sel.toString().replace(/\s+/g, " ").trim();
    if (!quote) return null;
    var node = range.commonAncestorContainer;
    var el = node.nodeType === 1 ? node : node.parentElement;
    if (!el || !document.body.contains(el)) return null;
    var rect = range.getBoundingClientRect();
    return {
      selector: cssPath(el).slice(0, 255),
      quote: quote.slice(0, 500),
      top: rect.top,
      left: rect.left,
      bottom: rect.bottom
    };
  }

  if (!EDITING) {
    var selTimer;
    document.addEventListener("selectionchange", function () {
      clearTimeout(selTimer);
      selTimer = setTimeout(function () {
        post({ type: "selection", anchor: selectionAnchor() });
      }, 250);
    });
  }

  // Finds `quote` in the text under `root`, ignoring whitespace differences,
  // and returns a Range over it.
  function findQuote(root, quote) {
    var walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    var nodes = [], starts = [], text = "", node;
    while ((node = walker.nextNode())) {
      var parent = node.parentElement;
      if (parent && /^(script|style|template|noscript)$/i.test(parent.localName)) continue;
      nodes.push(node);
      starts.push(text.length);
      text += node.data;
    }
    // Collapse whitespace, remembering where each kept character came from.
    var flat = "", map = [], space = false;
    for (var i = 0; i < text.length; i++) {
      if (/\s/.test(text[i])) {
        if (!space && flat.length) { flat += " "; map.push(i); }
        space = true;
      } else {
        flat += text[i]; map.push(i); space = false;
      }
    }
    var at = flat.indexOf(quote);
    if (at < 0) return null;
    return rangeAt(nodes, starts, map[at], map[at + quote.length - 1] + 1);
  }

  function rangeAt(nodes, starts, from, to) {
    var range = document.createRange(), started = false;
    for (var i = 0; i < nodes.length; i++) {
      var end = starts[i] + nodes[i].data.length;
      if (!started && from < end) { range.setStart(nodes[i], from - starts[i]); started = true; }
      if (started && to <= end) { range.setEnd(nodes[i], to - starts[i]); return range; }
    }
    return null;
  }

  function locate(anchor) {
    var el = null;
    try { el = anchor.selector ? document.querySelector(anchor.selector) : null; } catch (e) { el = null; }
    if (!anchor.quote) return null;
    return (el && findQuote(el, anchor.quote)) || findQuote(document.body, anchor.quote);
  }

  var styled = false;
  function addHighlightStyle() {
    if (styled) return;
    styled = true;
    var style = document.createElement("style");
    style.setAttribute("data-sideboard-bridge", "");
    style.textContent =
      "::highlight(sideboard-comment){background:rgba(250,204,21,.35)}" +
      "::highlight(sideboard-comment-active){background:rgba(250,204,21,.8)}";
    document.head.appendChild(style);
  }

  // Uses the CSS Custom Highlight API, so the artifact's DOM is never touched.
  function highlight(anchors, active) {
    var found = [];
    var ranges = [], activeRange = null;
    anchors.forEach(function (anchor) {
      var range = locate(anchor);
      if (!range) return;
      found.push(anchor.id);
      if (anchor.id === active) activeRange = range;
      else ranges.push(range);
    });
    if (window.CSS && CSS.highlights && window.Highlight) {
      addHighlightStyle();
      CSS.highlights.set("sideboard-comment", new Highlight(...ranges));
      CSS.highlights.set("sideboard-comment-active", new Highlight(...(activeRange ? [activeRange] : [])));
    }
    if (activeRange) {
      var rect = activeRange.getBoundingClientRect();
      window.scrollTo({ top: window.scrollY + rect.top - window.innerHeight / 3, behavior: "smooth" });
    }
    post({ type: "anchors", found: found });
  }

  onReady(function () {
    if (EDITING) startEditing();
    post({ type: "ready", mode: CONFIG.mode });
  });
})(__SIDEBOARD_CONFIG__);
