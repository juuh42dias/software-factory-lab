require "sqlite3"

module Runs
  # Leitor do SQLite mantido pelo runtime supervised-agents (v0.2+, tabelas
  # `supervised_agents_*`) e suporte de leitura/migração para os arquivos
  # legados da v0.1 (`runs`, `agents`, `contexts`, `events`).
  #
  # A leitura abre o arquivo em modo somente-leitura para não interferir no
  # processo do runtime; a migração legada é explícita e roda antes de um
  # `resume` (o CLI novo só entende o schema com prefixo).
  class SupervisedStore
    class MigrationError < StandardError; end

    TABLES = {
      current: {
        runs: "supervised_agents_runs",
        agents: "supervised_agents_agents",
        contexts: "supervised_agents_contexts",
        events: "supervised_agents_events"
      },
      legacy: {
        runs: "runs",
        agents: "agents",
        contexts: "contexts",
        events: "events"
      }
    }.freeze

    # Converte um arquivo SQLite da v0.1 para o schema da v0.2, preservando os
    # dados do checkpoint. Idempotente: devolve false se não há nada a migrar.
    def self.migrate_legacy!(path)
      path = path.to_s
      return false unless File.exist?(path)

      db = SQLite3::Database.new(path)
      db.busy_timeout = 5_000
      tables = table_names(db)
      if tables.include?("runs") && !tables.include?("supervised_agents_runs")
        missing = %w[agents contexts events].reject { |name| tables.include?(name) }
        if missing.any?
          raise MigrationError, "schema SQLite legado incompleto (faltam tabelas: #{missing.join(', ')})"
        end
      else
        return false
      end

      db.transaction do
        db.execute("ALTER TABLE runs RENAME TO supervised_agents_runs")
        db.execute("ALTER TABLE agents RENAME TO supervised_agents_agents")
        db.execute("ALTER TABLE contexts RENAME TO supervised_agents_contexts")
        db.execute("ALTER TABLE events RENAME TO supervised_agents_events")

        run_columns = db.execute("PRAGMA table_info(supervised_agents_runs)").map { |row| row[1] }
        db.execute("ALTER TABLE supervised_agents_runs ADD COLUMN idempotency_key TEXT") unless run_columns.include?("idempotency_key")
        db.execute("ALTER TABLE supervised_agents_runs ADD COLUMN halt_reason TEXT") unless run_columns.include?("halt_reason")

        db.execute("DROP INDEX IF EXISTS idx_agents_run")
        db.execute("DROP INDEX IF EXISTS idx_events_run")
        db.execute("CREATE INDEX IF NOT EXISTS idx_supervised_agents_runs_status ON supervised_agents_runs(status)")
        db.execute(<<~SQL)
          CREATE UNIQUE INDEX IF NOT EXISTS idx_supervised_agents_runs_idempotency_live
          ON supervised_agents_runs(idempotency_key)
          WHERE idempotency_key IS NOT NULL AND status IN ('running', 'interrupted', 'halted')
        SQL
        db.execute("CREATE INDEX IF NOT EXISTS idx_supervised_agents_agents_run ON supervised_agents_agents(run_id)")
        db.execute("CREATE INDEX IF NOT EXISTS idx_supervised_agents_events_run ON supervised_agents_events(run_id, id)")
      end
      true
    rescue SQLite3::Exception => e
      raise MigrationError, e.message
    ensure
      db&.close
    end

    def self.table_names(db)
      db.execute("SELECT name FROM sqlite_master WHERE type = 'table'").map do |row|
        row.is_a?(Hash) ? row["name"] : Array(row).first
      end
    end

    def initialize(path)
      @path = path.to_s
    end

    # Devolve { run:, agents:, events: } do run mais recente do arquivo, ou nil.
    def read
      return nil unless File.exist?(@path)

      db = SQLite3::Database.new(@path, readonly: true)
      db.results_as_hash = true
      db.busy_timeout = 2_000

      schema = schema_for(db)
      return nil unless schema

      run = db.get_first_row("SELECT * FROM #{schema[:runs]} ORDER BY created_at DESC, id DESC LIMIT 1")
      return nil unless run

      agents = db.execute(<<~SQL, [ run["id"] ])
        SELECT a.*, c.step AS context_step
        FROM #{schema[:agents]} a
        LEFT JOIN #{schema[:contexts]} c ON c.agent_id = a.id
        WHERE a.run_id = ?
        ORDER BY a.created_at ASC, a.id ASC
      SQL
      events = db.execute("SELECT * FROM #{schema[:events]} WHERE run_id = ? ORDER BY id ASC", [ run["id"] ])
      { run: run, agents: agents, events: events }
    rescue SQLite3::Exception
      nil
    ensure
      db&.close
    end

    private

    def schema_for(db)
      tables = self.class.table_names(db)
      TABLES.each_value do |schema|
        return schema if schema.values.all? { |name| tables.include?(name) }
      end
      nil
    end
  end
end
