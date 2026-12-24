import { Controller } from "@hotwired/stimulus"

// Shows a briefing as it's written. Its text is only ever treated as text.
export default class extends Controller {
  static targets = ["ask", "lines", "problem"]
  static values = { url: String }

  connect() {
    this.askTarget.hidden = false
  }

  disconnect() {
    this.source?.close()
  }

  start() {
    this.askTarget.disabled = true
    this.problemTarget.textContent = ""
    this.linesTarget.replaceChildren()
    this.source = new EventSource(this.urlValue)
    this.source.addEventListener("line", ({ data }) => this.add(JSON.parse(data)))
    this.source.addEventListener("done", () => this.finish())
    for (const type of ["failed", "error"]) this.source.addEventListener(type, () => this.fail())
  }

  add({ text, title, url }) {
    const line = document.createElement("li")
    if (url) {
      const link = document.createElement("a")
      link.href = url
      link.textContent = title
      line.append(link, " ")
    }
    line.append(text)
    this.linesTarget.append(line)
  }

  fail() {
    this.linesTarget.replaceChildren()
    this.problemTarget.textContent = "There's no briefing right now. Here is today's list."
    this.finish()
  }

  finish() {
    this.source.close()
    this.askTarget.disabled = false
  }
}
