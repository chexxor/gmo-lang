// Browser smoke test for the TodoMVC SEQ app.
// Run: node examples/todomvc-seq/browser-smoke.mjs
// Serves the app over HTTP and drives it in headless Chromium:
// add, toggle, mark-all, edit (save/escape/empty), routing,
// persistence across reload, and clear-completed visibility.
import { createServer } from "node:http"
import { readFile } from "node:fs/promises"
import { extname, join } from "node:path"
import { fileURLToPath } from "node:url"
import { chromium } from "playwright"

const here = fileURLToPath(new URL(".", import.meta.url))
const types = {
  ".html": "text/html", ".css": "text/css", ".js": "text/javascript",
  ".seq": "text/plain", ".mjs": "text/javascript",
}

const server = createServer(async (req, res) => {
  try {
    const path = join(here, req.url === "/" ? "index.html" : req.url.split("?")[0])
    const body = await readFile(path)
    res.writeHead(200, { "content-type": types[extname(path)] ?? "text/plain" })
    res.end(body)
  } catch {
    res.writeHead(404)
    res.end("not found")
  }
})
await new Promise((resolve) => server.listen(0, resolve))
const base = `http://127.0.0.1:${server.address().port}`

const browser = await chromium.launch()
const page = await browser.newPage()
const errors = []
page.on("pageerror", (e) => errors.push(String(e)))
page.on("console", (m) => { if (m.type() === "error") errors.push(m.text()) })

const items = () => page.$$eval("#todo-list li", (lis) =>
  lis.map((li) => ({
    text: li.querySelector("label").textContent,
    completed: li.classList.contains("completed"),
    editing: li.classList.contains("editing"),
  })))
const counterText = () => page.textContent("#todo-count")
const assert = (cond, msg) => { if (!cond) throw new Error("FAIL: " + msg) }

await page.goto(base)
await page.waitForSelector("#new-todo", { state: "visible" })

// No todos: #main and #footer hidden.
assert(await page.$eval("#main", (el) => el.hidden), "#main hidden when empty")
assert(await page.$eval("#footer", (el) => el.hidden), "#footer hidden when empty")

// Add two todos (Enter, trim, newest first).
await page.fill("#new-todo", "  Buy milk  ")
await page.keyboard.press("Enter")
await page.fill("#new-todo", "Call mum")
await page.keyboard.press("Enter")
assert(JSON.stringify(await items()) ===
  JSON.stringify([
    { text: "Call mum", completed: false, editing: false },
    { text: "Buy milk", completed: false, editing: false },
  ]), "two todos added newest first")
assert((await counterText()).includes("2 items left"), "counter pluralizes")
assert(await page.$eval("#footer", (el) => !el.hidden), "#footer visible with todos")
assert(await page.$eval("#clear-completed", (el) => el.hidden), "clear hidden with none completed")

// Empty input adds nothing.
await page.fill("#new-todo", "   ")
await page.keyboard.press("Enter")
assert((await items()).length === 2, "whitespace-only input adds nothing")

// Toggle one item via its checkbox.
await page.click("#todo-list li:nth-child(2) input.toggle")
assert((await items())[1].completed, "second item completed")
assert((await counterText()).includes("1 item left"), "counter singularizes")
assert(await page.$eval("#clear-completed", (el) => !el.hidden), "clear visible with a completed todo")

// Mark-all: completes everything, then un-completes everything.
await page.click("#toggle-all + label")
assert((await items()).every((i) => i.completed), "toggle-all completes all")
assert(await page.$eval("#toggle-all", (el) => el.checked), "mark-all checkbox checked when all done")
await page.click("#toggle-all + label")
assert((await items()).every((i) => !i.completed), "toggle-all un-completes all")

// Edit: double-click focuses, Enter saves trimmed title.
await page.dblclick("#todo-list li:nth-child(2) label")
assert((await items())[1].editing, "editing class on double-click")
await page.fill("#todo-list li:nth-child(2) input.edit", "  Buy eggs  ")
await page.keyboard.press("Enter")
assert((await items())[1].text === "Buy eggs", "edit saves trimmed title")
assert(!(await items())[1].editing, "editing class removed after Enter")

// Edit: Escape discards.
await page.dblclick("#todo-list li:nth-child(2) label")
await page.fill("#todo-list li:nth-child(2) input.edit", "discard me")
await page.keyboard.press("Escape")
assert((await items())[1].text === "Buy eggs", "Escape discards the edit")

// Edit: saving empty destroys the todo.
await page.dblclick("#todo-list li:nth-child(2) label")
await page.fill("#todo-list li:nth-child(2) input.edit", "   ")
await page.keyboard.press("Enter")
assert((await items()).length === 1, "empty edit destroys the todo")

// Routing: #/active hides completed, #/completed shows only completed.
await page.click("#todo-list li:nth-child(1) input.toggle")
await page.goto(base + "#/active")
await page.waitForFunction(() => document.querySelector(".filters a.selected")?.dataset.filter === "active")
assert((await items()).length === 0, "active filter hides completed todos")
assert(await page.$eval("#todo-list", (el) => el.children.length === 0), "list empty under active filter")
await page.goto(base + "#/completed")
await page.waitForFunction(() => document.querySelector(".filters a.selected")?.dataset.filter === "completed")
assert((await items()).length === 1, "completed filter shows completed todos")

// Persistence: reload keeps the state and the active filter.
await page.goto(base + "#/completed")
await page.reload()
await page.waitForFunction(() => document.querySelectorAll("#todo-list li").length === 1)
assert((await items())[0].text === "Call mum", "state persists across reload")
const stored = await page.evaluate(() => localStorage.getItem("todos-seq"))
assert(stored.includes('"completed":true'), "persistence key todos-seq stores id/title/completed shape")

// Clear completed removes completed todos and hides the button again.
await page.goto(base + "#/")
await page.waitForFunction(() => document.querySelector(".filters a.selected")?.dataset.filter === "all")
await page.click("#clear-completed")
assert((await items()).length === 0, "clear completed removes completed todos")
assert(await page.$eval("#clear-completed", (el) => el.hidden), "clear hidden after clearing")
assert(await page.$eval("#main", (el) => el.hidden), "#main hidden again when empty")

assert(errors.length === 0, "no page errors: " + errors.join("; "))
await browser.close()
server.close()
console.log("browser smoke ok: the SEQ TodoMVC page behaves per spec")
