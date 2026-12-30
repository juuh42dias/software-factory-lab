module Factory
  # As seis estações do fluxo kanban:
  # A fazer → Fazendo → Testando → Revisão → Deploy → Concluído.
  #
  # "Testando" é a fase de Q.A. (Fiscal de Obras testa e revisa com ceticismo,
  # checks rodam); "Revisão" é a decisão humana ou do engenheiro revisor
  # (Mestre de Obras, com auto-approve opcional); "Deploy" guarda as tarefas
  # aprovadas prontas para produção e "Concluído" as já implantadas.
  class Stations
    DEFINITIONS = [
      { key: "planned", label: "A fazer", tone: "idle", caption: "backlog e issues" },
      { key: "building", label: "Fazendo", tone: "working", caption: "agentes trabalhando" },
      { key: "testing", label: "Testando", tone: "info", caption: "Q.A. cético: testes e revisão de código" },
      { key: "review", label: "Revisão", tone: "review", caption: "pessoa ou engenheiro revisor" },
      { key: "deploy", label: "Deploy", tone: "done", caption: "prontas para produção" },
      { key: "done", label: "Concluído", tone: "done", caption: "implantadas em produção" }
    ].freeze

    PLANNED_STATUSES = %w[open changes_requested rejected].freeze

    class << self
      def definitions = DEFINITIONS

      def station_for(task, _proof = nil)
        case task.status
        when "running" then "building"
        when "testing" then "testing"
        when "in_review" then "review"
        when "approved" then "deploy"
        when "deployed" then "done"
        else "planned"
        end
      end

      # Devolve as seis estações na ordem do fluxo, cada uma com tasks/total.
      # limit: restringe quantos cartões vêm em cada estação (o total continua cheio).
      def for(tasks, limit: nil)
        tasks = tasks.to_a
        grouped = DEFINITIONS.each_with_object({}) { |definition, hash| hash[definition[:key]] = [] }

        tasks.each { |task| grouped[station_for(task)] << task }

        DEFINITIONS.map do |definition|
          list = grouped[definition[:key]]
          definition.merge(tasks: limit ? list.first(limit) : list, total: list.size)
        end
      end
    end
  end
end
