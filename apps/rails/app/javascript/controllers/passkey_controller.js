import { Controller } from "@hotwired/stimulus"

// Asks the browser to make or use a passkey. The page works without it: the element is
// hidden until this knows that passkeys are possible.
export default class extends Controller {
  static targets = ["name", "error"]
  static values = { optionsUrl: String, url: String }

  connect() {
    this.element.hidden = !window.PublicKeyCredential?.parseRequestOptionsFromJSON
  }

  add(event) {
    event.preventDefault()
    this.attempt(async () => {
      const publicKey = PublicKeyCredential.parseCreationOptionsFromJSON(await this.post(this.optionsUrlValue))
      const credential = await navigator.credentials.create({ publicKey })
      return { credential: credential.toJSON(), name: this.nameTarget.value }
    })
  }

  signIn() {
    this.attempt(async () => {
      const publicKey = PublicKeyCredential.parseRequestOptionsFromJSON(await this.post(this.optionsUrlValue))
      const credential = await navigator.credentials.get({ publicKey })
      return { credential: credential.toJSON() }
    })
  }

  async attempt(ask) {
    this.errorTarget.hidden = true
    try {
      const { location } = await this.post(this.urlValue, await ask())
      window.location.assign(location)
    } catch (error) {
      // The browser's own messages are for developers.
      this.errorTarget.textContent = error.fromServer ? error.message : "No passkey was used. Try again."
      this.errorTarget.hidden = false
    }
  }

  async post(url, body = {}) {
    const response = await fetch(url, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content,
      },
      body: JSON.stringify(body),
    })
    const result = await response.json()
    if (!response.ok) throw Object.assign(new Error(result.error), { fromServer: true })
    return result
  }
}
