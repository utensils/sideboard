// Code mode: CodeMirror over the artifact's HTML.
//
// The document is fetched with a reply rather than rendered into the DOM, so
// LiveView never diffs megabytes of markup. Changes are sent (debounced) for
// the live preview, which the server serves from the usercontent origin;
// nothing is ever rendered into the app page itself.
//
// When the server sends `theirs`, the editor opens as a merge view: their
// version on the left (read-only), the person's draft on the right.
import {EditorView, basicSetup} from "codemirror"
import {EditorState} from "@codemirror/state"
import {html} from "@codemirror/lang-html"
import {MergeView} from "@codemirror/merge"

const PREVIEW_DELAY = 500

export default {
  mounted() {
    this.timer = null
    this.pushEvent("code_init", {}, reply => this.open(reply))
    this.handleEvent("code:collect", () => {
      this.pushEvent("code_submit", {html: this.current()})
    })
  },

  open({html: source, theirs}) {
    const extensions = [
      basicSetup,
      html(),
      EditorView.lineWrapping,
      EditorView.updateListener.of(update => {
        if (update.docChanged) this.changed()
      }),
    ]

    this.el.replaceChildren()

    if (typeof theirs === "string") {
      this.merge = new MergeView({
        a: {doc: theirs, extensions: [basicSetup, html(), EditorView.lineWrapping, EditorState.readOnly.of(true), EditorView.editable.of(false)]},
        b: {doc: source, extensions},
        parent: this.el,
        collapseUnchanged: {margin: 3, minSize: 6},
      })
      this.view = this.merge.b
    } else {
      this.view = new EditorView({doc: source, extensions, parent: this.el})
    }
  },

  current() {
    return this.view ? this.view.state.doc.toString() : ""
  },

  changed() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.pushEvent("code_changed", {html: this.current()}), PREVIEW_DELAY)
  },

  destroyed() {
    clearTimeout(this.timer)
    if (this.merge) this.merge.destroy()
    else if (this.view) this.view.destroy()
  },
}
