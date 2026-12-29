import { Controller } from "@hotwired/stimulus"

// Atualiza uma região da página via fetch enquanto ela contiver [data-live="true"].
// Substitui apenas o conteúdo de data-poll-target="content", preservando o controller
// (e os campos de formulário fora da região). Pausa enquanto o usuário edita.
export default class extends Controller {
  static targets = ["content"]
  static values = { url: String, interval: { type: Number, default: 2500 } }

  connect() {
    this.timer = null
    this.onVisibility = () => {
      if (!document.hidden && this.live()) this.schedule(80)
    }
    document.addEventListener("visibilitychange", this.onVisibility)
    if (this.live()) this.schedule(this.intervalValue)
  }

  disconnect() {
    clearTimeout(this.timer)
    document.removeEventListener("visibilitychange", this.onVisibility)
  }

  live() {
    return Array.from(this.contentTarget.querySelectorAll("[data-live]")).some((el) => el.dataset.live === "true")
  }

  schedule(delay = this.intervalValue) {
    clearTimeout(this.timer)
    if (!this.live()) return
    this.timer = setTimeout(() => this.tick(), delay)
  }

  isEditing() {
    const active = document.activeElement
    if (active && this.contentTarget.contains(active) && active.matches("input, textarea, select") && active.type !== "hidden") {
      return true
    }
    const fields = this.contentTarget.querySelectorAll("textarea, input")
    return Array.from(fields).some((field) => {
      if (field.disabled || ["hidden", "checkbox", "radio", "submit", "button", "file"].includes(field.type)) return false
      return field.value !== field.defaultValue
    })
  }

  async tick() {
    if (document.hidden) return
    if (this.isEditing()) {
      this.schedule(this.intervalValue)
      return
    }
    try {
      const response = await fetch(this.urlValue, {
        headers: { Accept: "text/html", "X-Requested-With": "fetch" },
        cache: "no-store"
      })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)
      const html = await response.text()
      if (!this.isEditing()) {
        this.contentTarget.innerHTML = html
        document.dispatchEvent(new CustomEvent("poll:updated", { detail: { element: this.element } }))
      }
    } catch (error) {
      console.warn("[poll] atualização falhou:", error.message)
    }
    this.schedule(this.intervalValue)
  }
}
