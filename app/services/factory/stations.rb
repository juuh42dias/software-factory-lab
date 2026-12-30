module Factory
  # As cinco estações da esteira, inspiradas no board de Lauren Tan:
  # Planejado → Construindo → Provando → Precisa de você → Entregue.
  #
  # "Provando" e "Precisa de você" dividem as tarefas em revisão pela prova:
  # só chega em "Precisa de você" quando a execução tem resultado e todos os
  # checks passaram; sem prova, a tarefa fica em "Provando".
  class Stations
    DEFINITIONS = [
      { key: "planned", label: "Planejado", tone: "idle", caption: "para despachar" },
      { key: "building", label: "Construindo", tone: "working", caption: "agentes no workspace" },
      { key: "proving", label: "Provando", tone: "info", caption: "falta prova" },
      { key: "needs_you", label: "Precisa de você", tone: "review", caption: "só o que precisa de decisão" },
      { key: "delivered", label: "Entregue", tone: "done", caption: "nada sem prova" }
    ].freeze

    PLANNED_STATUSES = %w[open changes_requested rejected].freeze

    class << self
      def definitions = DEFINITIONS

      def station_for(task, proof = nil)
        case task.status
        when "running" then "building"
        when "in_review" then (proof || Factory::Proof.for(task)).ready? ? "needs_you" : "proving"
        when "approved" then "delivered"
        else "planned"
        end
      end

      # Devolve as cinco estações na ordem da esteira, cada uma com tasks/total.
      # limit: restringe quantos cartões vêm em cada estação (o total continua cheio).
      def for(tasks, limit: nil)
        tasks = tasks.to_a
        proofs = tasks.index_with { |task| Factory::Proof.for(task) }
        grouped = DEFINITIONS.each_with_object({}) { |definition, hash| hash[definition[:key]] = [] }

        tasks.each do |task|
          key = station_for(task, proofs[task])
          grouped[key] << task
        end

        DEFINITIONS.map do |definition|
          list = grouped[definition[:key]]
          definition.merge(tasks: limit ? list.first(limit) : list, total: list.size)
        end
      end
    end
  end
end
