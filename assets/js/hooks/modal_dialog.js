// The browser handles focus containment and makes the rest of the page inert.
export default {
  mounted() {
    this.opener = document.activeElement
    this.cancel = event => {
      event.preventDefault()
      this.pushEvent(this.el.dataset.dismiss, {})
    }
    this.el.addEventListener("cancel", this.cancel)
    this.el.showModal()
  },

  destroyed() {
    this.el.removeEventListener("cancel", this.cancel)
    this.el.close()
    if (this.opener?.isConnected) this.opener.focus()
  },
}
