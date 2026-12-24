import { Controller } from "@hotwired/stimulus"

// Preselects the browser's time zone, unless the form already has a choice.
export default class extends Controller {
  connect() {
    if (this.element.value !== "UTC") return

    const zone = Intl.DateTimeFormat().resolvedOptions().timeZone
    if ([...this.element.options].some((option) => option.value === zone)) this.element.value = zone
  }
}
