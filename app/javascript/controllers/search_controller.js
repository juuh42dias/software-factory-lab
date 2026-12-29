import { Controller } from "@hotwired/stimulus"

// Filtra agentes e projetos na tela da Fábrica (busca client-side).
export default class extends Controller {
  static targets = ["bar", "input"]

  connect() {
    this.onPollUpdated = () => this.apply()
    document.addEventListener("poll:updated", this.onPollUpdated)
  }

  disconnect() {
    document.removeEventListener("poll:updated", this.onPollUpdated)
  }

  toggle() {
    this.barTarget.hidden = !this.barTarget.hidden
    if (!this.barTarget.hidden) {
      this.inputTarget.focus()
    } else {
      this.inputTarget.value = ""
      this.apply()
    }
  }

  filter() {
    this.apply()
  }

  apply() {
    const query = this.inputTarget.value.trim().toLowerCase()
    const groups = Array.from(this.element.querySelectorAll("[data-search-group]"))
    let visibleTotal = 0

    groups.forEach((group) => {
      const groupText = (group.dataset.searchText || "").toLowerCase()
      let visibleInGroup = 0

      group.querySelectorAll("[data-search-item]").forEach((item) => {
        const haystack = `${groupText} ${(item.dataset.searchText || "").toLowerCase()}`
        const match = !query || haystack.includes(query)
        item.hidden = !match
        if (match) visibleInGroup += 1
      })

      const groupMatches = !query || visibleInGroup > 0
      group.hidden = !groupMatches
      const count = group.querySelector("[data-search-count]")
      if (count) count.textContent = visibleInGroup
      visibleTotal += visibleInGroup
    })

    const empty = this.element.querySelector("[data-search-empty]")
    if (empty) empty.hidden = !(groups.length > 0 && visibleTotal === 0)
  }
}
