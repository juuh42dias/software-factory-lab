import { Controller } from "@hotwired/stimulus"

// Torna as notas obrigatórias quando a decisão não é "Aprovar" (devolver ou
// rejeitar), sem exigir justificativa no aceite.
export default class extends Controller {
  static targets = ["decision", "notes"]

  connect() {
    this.update()
  }

  update() {
    if (!this.hasNotesTarget) return
    const selected = this.decisionTargets.find((radio) => radio.checked)?.value
    const required = Boolean(selected && selected !== "approve")
    this.notesTarget.required = required
    this.notesTarget.setAttribute("aria-required", required ? "true" : "false")
  }
}
