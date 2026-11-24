import assert from "node:assert/strict"
import test from "node:test"
import {chromium} from "playwright-core"

async function checkKeyboardDialog(page, trigger, name) {
  await trigger.focus()
  await page.keyboard.press("Enter")
  const dialog = page.getByRole("dialog", {name})
  await dialog.waitFor()
  assert.equal(await dialog.evaluate(el => el.matches(":modal") && el.contains(document.activeElement)), true)

  // Native modality keeps even an explicit attempt to refocus the opener
  // from reaching controls behind the dialog.
  await trigger.evaluate(el => el.focus())
  assert.equal(await dialog.evaluate(el => el.contains(document.activeElement)), true)

  await page.keyboard.press("Tab")
  await page.keyboard.press("Shift+Tab")
  await page.keyboard.press("Escape")
  await dialog.waitFor({state: "detached"})
  assert.equal(await trigger.evaluate(el => el === document.activeElement), true)
}

test("Share, Diff and Review contain keyboard focus and restore it on Escape", {timeout: 45_000}, async t => {
  const browser = await chromium.launch({channel: "chrome"})
  t.after(() => browser.close())
  const page = await browser.newPage()

  await page.goto(new URL("/users/log-in", process.env.ARTIFACT_URL).href, {waitUntil: "domcontentloaded"})
  await page.locator("[data-phx-main].phx-connected").waitFor()
  await page.getByText("Use a password instead").click()
  await page.locator("#login_form_password input[type=email]").fill(process.env.EDITOR_EMAIL)
  await page.locator("#login_form_password input[type=password]").fill(process.env.EDITOR_PASSWORD)
  await page.getByRole("button", {name: "Log in only this time"}).click()
  await page.locator("#artifacts").waitFor()

  await page.goto(process.env.ARTIFACT_URL, {waitUntil: "domcontentloaded"})
  await page.locator("[data-phx-main].phx-connected").waitFor()
  await checkKeyboardDialog(page, page.locator("#open-share"), "Share a read-only link")

  await page.locator("#toggle-history").click()
  const changes = page.locator("#version-2").getByRole("button", {name: "Changes", exact: true})
  await checkKeyboardDialog(page, changes, "Changes from v1 to v2")

  await page.locator(".dropdown").filter({has: page.locator("#edit-text")}).getByRole("button", {name: "Edit", exact: true}).click()
  await page.locator("#edit-text").click()
  const body = page.frameLocator("#artifact-frame iframe").locator("body[contenteditable=true]")
  await body.click()
  await page.keyboard.type("!")
  await page.locator("#save-edit:enabled").waitFor()
  await checkKeyboardDialog(page, page.locator("#save-edit"), "Save as v3")
})
