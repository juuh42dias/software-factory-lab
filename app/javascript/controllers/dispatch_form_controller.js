import { Controller } from "@hotwired/stimulus"

// Mostra o campo "Modo" (IA real / Simulação) só quando a coordenação
// supervisionada está selecionada; agentes OpenCode ignoram esse campo.
export default class extends Controller {
  static targets = ["agent", "modeField"]

  connect() {
    this.refresh()
  }

  update() {
    this.refresh()
  }

  refresh() {
    const option = this.agentTarget.selectedOptions[0]
    const supervised = option?.dataset.engine === "supervised"
    this.modeFieldTarget.hidden = !supervised
  }
}
