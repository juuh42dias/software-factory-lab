import { Controller } from "@hotwired/stimulus"

// Seletor de pasta local para o workspace do projeto.
// Conversa com GET /diretorios (JSON, somente leitura, restrito às raízes permitidas).
export default class extends Controller {
  static targets = ["input", "repo", "dialog", "crumbs", "list", "status", "error", "current", "confirm"]
  static values = { url: String }

  connect() {
    this.currentPath = null
    this.currentRepository = null
  }

  async open(event) {
    event?.preventDefault()
    if (!this.hasDialogTarget) return
    if (typeof this.dialogTarget.showModal === "function") this.dialogTarget.showModal()
    else this.dialogTarget.setAttribute("open", "")

    const typed = this.inputTarget.value.trim()
    await this.load(typed || null, { fallbackToRoots: typed.length > 0 })
  }

  close() {
    if (!this.hasDialogTarget) return
    if (typeof this.dialogTarget.close === "function") this.dialogTarget.close()
    else this.dialogTarget.removeAttribute("open")
  }

  inputChanged() {}

  goTo(event) {
    event.preventDefault()
    this.load(event.currentTarget.dataset.path || null)
  }

  selectCurrent() {
    if (!this.currentPath) return
    this.inputTarget.value = this.currentPath
    if (this.hasRepoTarget && !this.repoTarget.value.trim() && this.currentRepository) {
      this.repoTarget.value = `https://github.com/${this.currentRepository}`
    }
    this.inputTarget.dispatchEvent(new Event("input", { bubbles: true }))
    this.inputTarget.dispatchEvent(new Event("change", { bubbles: true }))
    this.close()
  }

  async load(path, { fallbackToRoots = false, keepError = false } = {}) {
    if (!keepError) this.clearError()
    this.renderLoading()

    const url = new URL(this.urlValue, window.location.origin)
    if (path) url.searchParams.set("path", path)

    try {
      const response = await fetch(url.toString(), { headers: { Accept: "application/json" } })
      const data = await response.json().catch(() => ({}))
      if (!response.ok) {
        this.showError(data.error || "Não foi possível abrir esta pasta.")
        if (fallbackToRoots) {
          await this.load(null, { keepError: true })
          return
        }
        this.listTarget.replaceChildren()
        return
      }
      this.render(data)
    } catch (_error) {
      this.showError("Falha ao falar com o servidor. Tente de novo.")
      this.listTarget.replaceChildren()
    }
  }

  render(data) {
    this.currentPath = data.path || null
    this.currentRepository = data.repository || null
    this.renderCrumbs(data)
    this.renderEntries(data.entries || [])
    this.renderSelection()
  }

  renderCrumbs(data) {
    const crumbs = this.crumbsTarget
    crumbs.replaceChildren()
    crumbs.appendChild(this.crumbButton("Raízes", null, !data.path))
    const items = data.crumbs || []
    items.forEach((crumb, index) => {
      crumbs.appendChild(this.crumbSeparator())
      crumbs.appendChild(this.crumbButton(crumb.name, crumb.path, Boolean(data.path) && index === items.length - 1))
    })
  }

  crumbButton(label, path, current) {
    const button = document.createElement("button")
    button.type = "button"
    button.className = `dir-crumb${current ? " is-current" : ""}`
    button.textContent = label
    button.dataset.path = path || ""
    if (current) button.setAttribute("aria-current", "location")
    button.addEventListener("click", (event) => this.goTo(event))
    return button
  }

  crumbSeparator() {
    const span = document.createElement("span")
    span.className = "dir-crumb-sep"
    span.setAttribute("aria-hidden", "true")
    span.textContent = "/"
    return span
  }

  renderEntries(entries) {
    const list = this.listTarget
    list.replaceChildren()

    if (entries.length === 0) {
      const empty = document.createElement("li")
      empty.className = "dir-empty"
      empty.textContent = "Nenhuma subpasta aqui."
      list.appendChild(empty)
      return
    }

    entries.forEach((entry) => {
      const li = document.createElement("li")
      const button = document.createElement("button")
      button.type = "button"
      button.className = "dir-row"
      button.dataset.path = entry.path
      button.addEventListener("click", (event) => this.goTo(event))

      const icon = document.createElement("span")
      icon.className = "dir-row-icon"
      icon.innerHTML = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3.5 7.5A1.5 1.5 0 0 1 5 6h4.2l2 2.2H19a1.5 1.5 0 0 1 1.5 1.5v8.8A1.5 1.5 0 0 1 19 20H5a1.5 1.5 0 0 1-1.5-1.5v-11Z"/></svg>'
      button.appendChild(icon)

      const name = document.createElement("span")
      name.className = "dir-row-name"
      name.textContent = entry.name
      button.appendChild(name)

      if (entry.git) {
        const tag = document.createElement("span")
        tag.className = "dir-row-tag"
        tag.textContent = entry.repository ? `git · ${entry.repository}` : "git"
        button.appendChild(tag)
      }

      const chevron = document.createElement("span")
      chevron.className = "dir-row-chevron"
      chevron.setAttribute("aria-hidden", "true")
      chevron.innerHTML = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="m9 6 6 6-6 6"/></svg>'
      button.appendChild(chevron)

      li.appendChild(button)
      list.appendChild(li)
    })
  }

  renderSelection() {
    if (this.hasCurrentTarget) {
      this.currentTarget.textContent = this.currentPath || "Escolha uma raiz para explorar"
      this.currentTarget.classList.toggle("is-empty", !this.currentPath)
    }
    if (this.hasConfirmTarget) this.confirmTarget.disabled = !this.currentPath
    if (this.hasStatusTarget) {
      if (this.currentPath && this.currentRepository) {
        this.statusTarget.hidden = false
        this.statusTarget.textContent = `Repositório detectado nesta pasta: ${this.currentRepository}`
      } else {
        this.statusTarget.hidden = true
        this.statusTarget.textContent = ""
      }
    }
  }

  renderLoading() {
    const li = document.createElement("li")
    li.className = "dir-empty"
    li.textContent = "Carregando pastas…"
    this.listTarget.replaceChildren(li)
  }

  showError(message) {
    this.errorTarget.textContent = message
    this.errorTarget.hidden = false
  }

  clearError() {
    if (!this.hasErrorTarget) return
    this.errorTarget.hidden = true
    this.errorTarget.textContent = ""
  }
}
