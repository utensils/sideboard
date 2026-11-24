import assert from "node:assert/strict"
import test from "node:test"
import {chromium} from "playwright-core"

test("selecting and copying public text preserves the reader's live connection", {timeout: 30_000}, async t => {
  const browser = await chromium.launch({channel: "chrome"})
  t.after(() => browser.close())
  const page = await browser.newPage()

  // An automatic reconnect could otherwise hide the original channel crash.
  const joins = []
  const selections = []
  page.on("websocket", socket => {
    socket.on("framesent", ({payload}) => {
      const [, , topic, event, data] = JSON.parse(payload)
      if (!topic.startsWith("lv:")) return
      if (event === "phx_join") joins.push(topic)
      if (data?.event === "selection") selections.push(data)
    })
  })

  await page.goto(process.env.SHARED_URL, {waitUntil: "domcontentloaded"})
  await page.locator("[data-phx-main].phx-connected").waitFor()
  const paragraph = page.frameLocator("#artifact-frame iframe").getByText("Milestone", {exact: true})

  // Wait for the real, debounced selection notification from the sandboxed frame.
  await page.evaluate(() => {
    window.addEventListener("message", event => {
      if (event.source === document.querySelector("#artifact-frame iframe").contentWindow &&
          event.data?.type === "selection") window.selectedQuote = event.data.anchor?.quote
    })
  })

  await paragraph.evaluate(el => {
    el.ownerDocument.addEventListener("copy", event => {
      if (event.isTrusted) el.dataset.copied = el.ownerDocument.getSelection().toString()
    }, {once: true})
  })
  await paragraph.dblclick()
  await page.waitForFunction(() => window.selectedQuote === "Milestone")
  await page.keyboard.press("ControlOrMeta+c")
  assert.equal(await paragraph.getAttribute("data-copied"), "Milestone")

  // A heartbeat sent after the copy must make it back on the live socket.
  assert.equal(await page.evaluate(() => new Promise(resolve => {
    if (!window.liveSocket.getSocket().ping(() => resolve(true))) resolve(false)
  })), true)
  assert.equal(await page.locator("[data-phx-main].phx-connected").count(), 1)
  assert.equal(joins.length, 1)
  assert.equal(selections.length, 0)
})
