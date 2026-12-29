import { Controller } from "@hotwired/stimulus"

// Recolhe/expande o grupo de agentes de um projeto na árvore da Fábrica.
export default class extends Controller {
  static targets = ["body"]

  toggle() {
    const collapsed = !this.bodyTarget.hidden
    this.bodyTarget.hidden = collapsed
    this.element.dataset.collapsed = collapsed ? "true" : "false"
    const button = this.element.querySelector("[data-action~='collapse#toggle']")
    if (button) button.setAttribute("aria-expanded", collapsed ? "false" : "true")
  }
}
