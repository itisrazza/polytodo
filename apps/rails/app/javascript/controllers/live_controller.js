import { Controller } from "@hotwired/stimulus"

// Refreshes the page in place when someone else changes what it shows.
export default class extends Controller {
  static values = { url: String }

  connect() {
    this.source = new EventSource(this.urlValue)
    this.source.onmessage = () => {
      clearTimeout(this.timer)
      this.timer = setTimeout(() => window.Turbo.session.refresh(document.baseURI), 200)
    }
  }

  disconnect() {
    clearTimeout(this.timer)
    this.source.close()
  }
}
