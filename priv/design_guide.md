# Sideboard design guide

Artifacts are documents people read, share and come back to. Make them calm,
clear and quick to scan. This guide is opinionated on purpose: follow it unless
the person you're working for asks for something else.

## 1. The format

- **One self-contained HTML file.** Inline all CSS in `<style>` and all
  JavaScript in `<script>`. Start with `<!doctype html>`, `<html lang="en">`,
  `<meta charset="utf-8">`, `<meta name="viewport" content="width=device-width, initial-scale=1">`
  and a `<title>` that matches the artifact title.
- **External scripts, styles and fonts only from the workspace CDN allowlist**
  (`get_theme` returns it; by default `cdnjs.cloudflare.com`,
  `cdn.jsdelivr.net` and `unpkg.com`, plus Google Fonts). Pin exact versions,
  e.g. `https://cdn.jsdelivr.net/npm/chart.js@4.4.4/dist/chart.umd.min.js`.
- **No network calls.** `fetch`, XHR, WebSockets and form posts are blocked.
  Put the data in the page, as a JSON literal in a `<script>` if it's large.
- **Images:** inline SVG or `data:` URIs, or files from an allowlisted CDN.
  Images from other hosts will not load.
- **Sandboxed.** Artifacts run in a sandboxed frame without cookies or
  storage. Don't rely on `localStorage`, `alert()` or opening the page at the
  top level. Links open in a new tab.
- Keep files lean: under 1 MB is ideal, 5 MB is the hard limit.

## 2. Use the workspace theme

Call `get_theme` and paste its `css` into your `<style>` first, then build on
the custom properties instead of hard-coding colors and fonts. The default
theme is friendly and bright: white pages, a cobalt primary, a tangerine
accent, rounded corners and generous spacing. Load its fonts from Google Fonts
in your `<head>` (the theme falls back to system fonts if you don't):

```html
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Bricolage+Grotesque:opsz,wght@12..96,600..800&family=Figtree:wght@400..700&display=swap">
```

```css
body {
  margin: 0;
  background: var(--sb-color-bg);
  color: var(--sb-color-text);
  font: 16px/1.6 var(--sb-font-sans);
}
h1, h2, h3 { font-family: var(--sb-font-display); letter-spacing: -0.01em; line-height: 1.15; }
main { max-width: var(--sb-page-width); margin: 0 auto; padding: var(--sb-space-8) var(--sb-space-4); }
.card { background: var(--sb-color-surface); border: 1px solid var(--sb-color-border); border-radius: var(--sb-radius); }
```

- The theme already switches colors for dark mode with
  `prefers-color-scheme`. Never set only a background or only a text color;
  set both from tokens so dark mode stays readable.
- `--sb-font-display` is for headings and big numbers only; body text,
  tables and labels use `--sb-font-sans`.
- Charts: use `--sb-chart-1` … `--sb-chart-5` in order. Read them in JS with
  `getComputedStyle(document.documentElement).getPropertyValue("--sb-chart-1").trim()`.

## 3. Typography and layout

- One `<h1>` (the title), then `<h2>` sections and `<h3>` subsections. Never
  skip levels; headings are the document's outline.
- Body text 16px, line-height 1.5–1.7. Prose columns at most
  `var(--sb-measure)` (about 68 characters) wide. Wide content (tables,
  charts, card grids) may use the full `--sb-page-width`.
- Lead with the answer: a one-paragraph summary or a row of key numbers right
  under the title, details after.
- Spacing comes from the `--sb-space-*` scale. Separate sections with
  `--sb-space-12`, related items with `--sb-space-4`.
- Use `--sb-color-muted` for secondary text (captions, timestamps, units),
  never for anything the reader must read to understand the point.
- **Responsive down to 360px wide with no horizontal scrolling.** Use CSS grid
  with `repeat(auto-fit, minmax(240px, 1fr))` for cards, wrap wide tables in
  `<div style="overflow-x: auto">`, and give charts `max-width: 100%`.

## 4. Choosing components

| Need | Use |
|---|---|
| A handful of key numbers | Stat cards: big number, short label, optional delta in success/danger color |
| A trend over time | Line chart (Chart.js) |
| Comparing categories | Horizontal bar chart, sorted by value |
| Parts of a whole | Stacked bar; a pie only for 2–4 slices |
| Exact values to look up | A table: right-align numbers, zebra rows from `--sb-color-surface`, sticky header if long |
| A process, architecture or timeline | Mermaid diagram |
| A warning, decision or key takeaway | A callout box with a left border in warning/danger/primary |
| Long reference material | `<details>`/`<summary>` sections, collapsed by default |

Recommended libraries (from the allowlist, pinned): Chart.js 4 for charts,
Mermaid 11 for diagrams, and plain HTML/CSS for everything else. Don't pull in
a framework (React, Vue, Tailwind's CDN build) for a document; it slows the
page and fights the theme.

Don't add a chart when a sentence or a three-row table says it better. Every
chart needs a title that states the takeaway ("Signups doubled after launch"),
labeled axes with units, and the numbers available in text or a table.

## 5. Accessibility

- Text contrast at least 4.5:1 against its background (the theme tokens pass;
  check any colors you add).
- Meaningful `alt` text on images; `aria-hidden="true"` on decorative ones.
  Give each chart a `<figcaption>` or `aria-label` summarizing it.
- Don't convey meaning with color alone: pair red/green with ▲/▼, labels or
  icons.
- Interactive controls are real `<button>`s and `<label>`ed inputs, reachable
  by keyboard, with a visible focus style.
- Respect `prefers-reduced-motion`: no autoplaying animations when it is set.

## 6. Editing someone else's artifact

People and agents edit the same document. Each saved HTML change creates a
version that workspace members can inspect and editors can restore. The title,
description, folder, and tags keep their current values through a restore.

1. **Read first.** Call `get_artifact` right before you change anything, and
   note its `version` and `metadata_revision`.
2. **Check open comments** with `list_comments`. They often say what needs to
   change; reply or resolve the ones you address.
3. **Prefer `edit_artifact`** with small, exact replacements. Copy
   `old_string` verbatim from the HTML, with enough context to match exactly
   once. Use `replace_artifact` only for genuine rewrites.
4. **Preserve other people's work.** Don't reformat, reorder or "tidy" parts
   you weren't asked to change; it makes the history and diffs useless.
5. **Pass `base_version`** from your read. On `version_conflict`, someone else
   saved first: re-read, check whether your change still applies, and retry
   on the new version. Never blindly reapply a full replacement over their
   change.
6. **Write a real `change_summary`**: what changed and why, in one sentence
   ("Updated Q3 revenue to the audited figure from finance").
7. To update the title, description, folder, or tags, call
   `update_artifact_metadata` with the `base_version` and
   `base_metadata_revision` from your read. On `metadata_conflict`, reread
   the current fields and reconcile the change before submitting it again.

## 7. Before you publish

- Search first (`search_artifacts`): update the existing artifact instead of
  creating a near-duplicate.
- Give it a specific title, a one-sentence description and a few tags, and
  file it in a folder (`list_folders`).
- Check: renders at phone width, works in dark mode, no console errors, no
  external hosts outside the allowlist, data is current and its source is
  stated.
