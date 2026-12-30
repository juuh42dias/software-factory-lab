module Factory
  # Prova de uma entrega antes da revisão: o que já foi demonstrado
  # (execução de trabalho concluída com resultado e checks verdes) e o que falta.
  # A prova é a porteira de Testando → Revisão (junto com o Q.A.) e também
  # libera o cartão de Revisão para ir a Deploy; runs de Q.A. e de revisão
  # automática não contam como execução de trabalho.
  class Proof
    Item = Struct.new(:key, :label, :status, :detail, keyword_init: true) do
      def ok? = status == :ok
    end

    BLOCKING_KEYS = %w[execution checks].freeze

    def self.for(task) = new(task)

    def initialize(task)
      @task = task
    end

    def items
      @items ||= [ execution_item, checks_item, pull_request_item ].compact
    end

    def ready?
      items.any? { |item| item.key == "execution" && item.ok? } &&
        items.any? { |item| item.key == "checks" && item.ok? }
    end

    def blocking_item
      items.find { |item| BLOCKING_KEYS.include?(item.key) && !item.ok? }
    end

    # Frase curta para o cartão do quadro ou para o cabeçalho da tarefa.
    def summary
      return "#{checks_detail} · execução ok" if ready?

      blocking_item&.detail || "Sem prova"
    end

    private

    # Só execuções de trabalho contam como prova; Runs de revisão automática
    # (kind "review") ficam de fora.
    def latest_run
      runs = @task.runs
      if runs.loaded?
        runs.select(&:work?).max_by { |run| [ run.created_at.to_f, run.id ] }
      else
        @task.latest_run
      end
    end

    def execution_item
      run = latest_run
      if run.nil?
        Item.new(key: "execution", label: "Execução", status: :missing, detail: "Nenhuma execução registrada")
      elsif run.status == "completed" && run.result.present?
        Item.new(key: "execution", label: "Execução", status: :ok, detail: "Execução ##{run.id} concluída com resultado")
      elsif %w[queued running].include?(run.status)
        Item.new(key: "execution", label: "Execução", status: :pending, detail: "Execução ##{run.id} em andamento")
      elsif run.status == "completed"
        Item.new(key: "execution", label: "Execução", status: :missing, detail: "Execução ##{run.id} terminou sem resultado")
      else
        Item.new(key: "execution", label: "Execução", status: :failed, detail: "Execução ##{run.id} terminou como #{run.status_label.downcase}")
      end
    end

    def checks_item
      checks = @task.checks.to_a
      return Item.new(key: "checks", label: "Checks", status: :missing, detail: "Nenhum check definido") if checks.empty?

      total = checks.size
      passed = checks.count { |check| check.status == "passed" }
      failed = checks.count { |check| %w[failed error].include?(check.status) }
      running = checks.count { |check| %w[queued running].include?(check.status) }

      if passed == total
        Item.new(key: "checks", label: "Checks", status: :ok, detail: "#{passed}/#{total} checks ok")
      elsif failed.positive?
        Item.new(key: "checks", label: "Checks", status: :failed, detail: "#{failed} de #{total} check(s) com falha")
      elsif running.positive?
        Item.new(key: "checks", label: "Checks", status: :pending, detail: "#{running} de #{total} check(s) rodando")
      else
        Item.new(key: "checks", label: "Checks", status: :pending, detail: "#{total - passed} de #{total} check(s) não rodados")
      end
    end

    def checks_detail
      item = items.find { |candidate| candidate.key == "checks" }
      item&.detail.to_s
    end

    def pull_request_item
      return nil if @task.pr_url.blank?

      state = @task.pr_state.presence || "vinculado"
      merged = state.to_s.downcase.include?("merged")
      Item.new(key: "pull_request", label: "Pull request", status: merged ? :ok : :info, detail: "PR #{state}")
    end
  end
end
