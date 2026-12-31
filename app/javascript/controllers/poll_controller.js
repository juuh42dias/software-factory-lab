import { Controller } from "@hotwired/stimulus"

// Atualiza uma região da página via fetch enquanto ela contiver [data-live="true"].
// Substitui apenas o conteúdo de data-poll-target="content", preservando o controller
// (e os campos de formulário fora da região). Pausa enquanto o usuário edita ou
// interage com qualquer elemento focado dentro da região; preserva <details>
// abertos e só troca o HTML quando algo realmente mudou.
export default class extends Controller {
  static targets = ["content"]
  static values = { url: String, interval: { type: Number, default: 2500 } }

  connect() {
    this.timer = null
    this.onVisibility = () => {
      if (!document.hidden && this.live()) this.schedule(80)
    }
    document.addEventListener("visibilitychange", this.onVisibility)
    this.reorderPanels()
    if (this.live()) this.schedule(this.intervalValue)
  }

  // Em Revisão/Testando o CSS já coloca a decisão/Q.A. no topo; mover também no
  // DOM mantém a ordem de tabulação igual à ordem visual.
  reorderPanels() {
    const stack = this.contentTarget.querySelector(".task-live-stack.is-reviewing")
    if (!stack) return
    const review = stack.querySelector(":scope > [data-panel='review']")
    const execution = stack.querySelector(":scope > [data-panel='execution']")
    if (review && execution && review.compareDocumentPosition(execution) & Node.DOCUMENT_POSITION_PRECEDING) {
      stack.insertBefore(review, execution)
    }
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
    // Qualquer foco dentro da região (inclusive links, botões, <summary> e
    // rádios) pausa a troca de HTML para não perder foco/posição do usuário.
    if (active && this.contentTarget.contains(active) && active !== document.body) {
      return true
    }

    const fields = this.contentTarget.querySelectorAll("textarea, input, select")
    return Array.from(fields).some((field) => {
      if (field.disabled || ["hidden", "submit", "button", "file"].includes(field.type)) return false
      if (field.type === "radio" || field.type === "checkbox") return field.checked !== field.defaultChecked
      if (field.tagName === "SELECT") {
        return Array.from(field.options).some((option) => option.selected !== option.defaultSelected)
      }
      return field.value !== field.defaultValue
    })
  }

  openDetailsKeys() {
    return Array.from(this.contentTarget.querySelectorAll("details"))
      .filter((details) => details.open)
      .map((details) => details.querySelector("summary")?.textContent.trim() || "")
      .filter(Boolean)
  }

  restoreDetails(keys) {
    if (keys.length === 0) return
    Array.from(this.contentTarget.querySelectorAll("details")).forEach((details) => {
      const key = details.querySelector("summary")?.textContent.trim() || ""
      if (keys.includes(key)) details.open = true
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
      if (!this.isEditing() && !this.contentTarget.contains(document.activeElement)) {
        const details = this.openDetailsKeys()
        const changed = this.contentTarget.innerHTML !== html
        if (changed) {
          this.contentTarget.innerHTML = html
          this.reorderPanels()
          this.restoreDetails(details)
          this.element.classList.remove("is-poll-error")
          this.element.removeAttribute("title")
          document.dispatchEvent(new CustomEvent("poll:updated", { detail: { element: this.element } }))
        }
      }
    } catch (error) {
      console.warn("[poll] atualização falhou:", error.message)
      this.element.classList.add("is-poll-error")
      this.element.title = "Atualização automática indisponível no momento. Tentando novamente…"
    }
    this.schedule(this.intervalValue)
  }
}
