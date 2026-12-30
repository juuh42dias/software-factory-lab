import { Controller } from "@hotwired/stimulus"

// Trabalho: arrastar cartões de "Precisa de você" para Entregue (aprovar) ou
// Planejado (devolver com decisão e notas). O envio é um POST de formulário
// comum (com CSRF do Rails); o servidor valida a transição e redireciona de
// volta para a esteira.
export default class extends Controller {
  static targets = ["column", "moveForm", "moveTo", "moveNotes", "dialog", "dialogTask", "notes"]
  static values = { moveTemplate: String }

  connect() {
    this.dragged = null
    this.pendingTaskId = null
  }

  dragStart(event) {
    this.dragged = event.currentTarget
    this.dragged.classList.add("is-dragging")
    this.element.classList.add("is-dragging")
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", event.currentTarget.dataset.taskId)
  }

  dragEnd() {
    if (this.dragged) this.dragged.classList.remove("is-dragging")
    this.dragged = null
    this.element.classList.remove("is-dragging")
    this.columnTargets.forEach((column) => column.classList.remove("is-dragover"))
  }

  dragOver(event) {
    if (!this.dragged) return
    const column = event.currentTarget
    if (!this.droppable(column)) return
    event.preventDefault()
    event.dataTransfer.dropEffect = "move"
    column.classList.add("is-dragover")
  }

  dragLeave(event) {
    const column = event.currentTarget
    if (column.contains(event.relatedTarget)) return
    column.classList.remove("is-dragover")
  }

  drop(event) {
    if (!this.dragged) return
    const column = event.currentTarget
    if (!this.droppable(column)) return
    event.preventDefault()

    const taskId = this.dragged.dataset.taskId
    const taskTitle = this.dragged.dataset.taskTitle
    const target = column.dataset.column
    this.dragEnd()

    if (target === "planned") {
      this.openDialog(taskId, taskTitle)
    } else {
      this.submitMove(taskId, "approved", "")
    }
  }

  confirmReturn(event) {
    event.preventDefault()
    const notes = this.notesTarget.value.trim()
    if (!notes || !this.pendingTaskId) {
      this.notesTarget.focus()
      return
    }
    const decision = this.element.querySelector('input[name="decision"]:checked')?.value || "changes_requested"
    const taskId = this.pendingTaskId
    this.closeDialog()
    this.submitMove(taskId, decision, notes)
  }

  closeDialog() {
    this.pendingTaskId = null
    if (!this.hasDialogTarget) return
    if (typeof this.dialogTarget.close === "function") this.dialogTarget.close()
    else this.dialogTarget.removeAttribute("open")
  }

  openDialog(taskId, taskTitle) {
    if (!this.hasDialogTarget) return
    this.pendingTaskId = taskId
    this.dialogTaskTarget.textContent = `"${taskTitle}" vai voltar para o Planejado como mudanças solicitadas ou rejeitada. Descreva o motivo.`
    this.notesTarget.value = ""
    if (typeof this.dialogTarget.showModal === "function") this.dialogTarget.showModal()
    else this.dialogTarget.setAttribute("open", "")
    window.setTimeout(() => this.notesTarget.focus(), 50)
  }

  submitMove(taskId, to, notes) {
    this.moveFormTarget.action = this.moveTemplateValue.replace("TASK_ID", encodeURIComponent(taskId))
    this.moveToTarget.value = to
    this.moveNotesTarget.value = notes
    this.moveFormTarget.submit()
  }

  droppable(column) {
    return column.dataset.droppable === "true"
  }
}
