require "sqlite3"

module Runs
  # Leitor somente-leitura do SQLite mantido pelo runtime supervised-agents.
  # O schema pertence à gem (runs, agents, contexts, events).
  class SupervisedStore
    def initialize(path)
      @path = path.to_s
    end

    # Devolve { run:, agents:, events: } do run mais recente do arquivo, ou nil.
    def read
      return nil unless File.exist?(@path)

      db = SQLite3::Database.new(@path, readonly: true)
      db.results_as_hash = true
      db.busy_timeout = 2000

      run = db.get_first_row("SELECT * FROM runs ORDER BY created_at DESC, rowid DESC LIMIT 1")
      return nil unless run

      agents = db.execute(<<~SQL, [ run["id"] ])
        SELECT a.*, c.step AS context_step
        FROM agents a
        LEFT JOIN contexts c ON c.agent_id = a.id
        WHERE a.run_id = ?
        ORDER BY a.created_at ASC, a.rowid ASC
      SQL
      events = db.execute("SELECT * FROM events WHERE run_id = ? ORDER BY id ASC", [ run["id"] ])
      { run: run, agents: agents, events: events }
    rescue SQLite3::Exception
      nil
    ensure
      db&.close
    end
  end
end
