require "test_helper"

class Runs::SupervisedStoreTest < ActiveSupport::TestCase
  test "lê o banco legado e migra tabelas/colunas para o schema v0.2 preservando o checkpoint" do
    with_temp_dir do |dir|
      path = File.join(dir, "legacy.sqlite3")
      db = SQLite3::Database.new(path)
      db.execute_batch(<<~SQL)
        CREATE TABLE runs (id TEXT PRIMARY KEY, goal TEXT NOT NULL, status TEXT NOT NULL, result TEXT, error TEXT,
          config TEXT NOT NULL DEFAULT '{}', created_at TEXT NOT NULL, updated_at TEXT NOT NULL, completed_at TEXT);
        CREATE TABLE agents (id TEXT PRIMARY KEY, run_id TEXT NOT NULL REFERENCES runs(id) ON DELETE CASCADE,
          parent_id TEXT REFERENCES agents(id) ON DELETE SET NULL, name TEXT NOT NULL, role TEXT NOT NULL, task TEXT,
          status TEXT NOT NULL, result TEXT, error TEXT, generation INTEGER NOT NULL DEFAULT 1,
          restart_count INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, UNIQUE(run_id, name));
        CREATE INDEX idx_agents_run ON agents(run_id);
        CREATE TABLE contexts (agent_id TEXT PRIMARY KEY REFERENCES agents(id) ON DELETE CASCADE,
          step INTEGER NOT NULL DEFAULT 0, generation INTEGER NOT NULL DEFAULT 1, data TEXT NOT NULL, updated_at TEXT NOT NULL);
        CREATE TABLE events (id INTEGER PRIMARY KEY AUTOINCREMENT, run_id TEXT NOT NULL REFERENCES runs(id) ON DELETE CASCADE,
          agent_id TEXT, type TEXT NOT NULL, payload TEXT NOT NULL DEFAULT '{}', created_at TEXT NOT NULL);
        CREATE INDEX idx_events_run ON events(run_id, id);
        INSERT INTO runs (id, goal, status, config, created_at, updated_at)
          VALUES ('run_old', 'Planejar', 'interrupted', '{"provider":"mock"}', '2026-12-30T10:00:00.000Z', '2026-12-30T10:00:01.000Z');
        INSERT INTO agents (id, run_id, name, role, status, created_at, updated_at)
          VALUES ('agt_root', 'run_old', 'supervisor', 'supervisor', 'interrupted', '2026-12-30T10:00:00.000Z', '2026-12-30T10:00:01.000Z');
        INSERT INTO contexts (agent_id, step, generation, data, updated_at)
          VALUES ('agt_root', 2, 1, '{"messages":[]}', '2026-12-30T10:00:01.000Z');
        INSERT INTO events (run_id, agent_id, type, payload, created_at)
          VALUES ('run_old', 'agt_root', 'run_interrupted', '{}', '2026-12-30T10:00:01.000Z');
      SQL
      db.close

      legacy = Runs::SupervisedStore.new(path).read
      assert_equal "run_old", legacy[:run]["id"]
      assert_equal "interrupted", legacy[:run]["status"]
      assert_equal 2, legacy[:agents].first["context_step"]
      assert_equal [ "run_interrupted" ], legacy[:events].map { |event| event["type"] }

      assert Runs::SupervisedStore.migrate_legacy!(path)
      assert_not Runs::SupervisedStore.migrate_legacy!(path), "migração deve ser idempotente"

      db = SQLite3::Database.new(path)
      tables = db.execute("SELECT name FROM sqlite_master WHERE type = 'table'").flatten
      assert_includes tables, "supervised_agents_runs"
      assert_includes tables, "supervised_agents_agents"
      assert_includes tables, "supervised_agents_contexts"
      assert_includes tables, "supervised_agents_events"
      assert_not_includes tables, "runs"
      columns = db.execute("PRAGMA table_info(supervised_agents_runs)").map { |row| row[1] }
      assert_includes columns, "idempotency_key"
      assert_includes columns, "halt_reason"
      assert_empty db.execute("PRAGMA foreign_key_check")
      db.close

      current = Runs::SupervisedStore.new(path).read
      assert_equal "Planejar", current[:run]["goal"]
      assert_equal "run_old", current[:agents].first["run_id"]
      assert_equal "supervisor", current[:agents].first["name"]
      assert_equal 2, current[:agents].first["context_step"]
      assert_equal 1, current[:events].size
    end
  end

  test "migrate_legacy! devolve false para arquivo ausente ou já no schema novo" do
    with_temp_dir do |dir|
      assert_not Runs::SupervisedStore.migrate_legacy!(File.join(dir, "nao-existe.sqlite3"))
      path = File.join(dir, "novo.sqlite3")
      db = SQLite3::Database.new(path)
      db.execute("CREATE TABLE supervised_agents_runs (id TEXT PRIMARY KEY)")
      db.close
      assert_not Runs::SupervisedStore.migrate_legacy!(path)
    end
  end
test "schema legado parcial levanta MigrationError em vez de rodar CLI novo sobre banco incompleto" do
    with_temp_dir do |dir|
      path = File.join(dir, "parcial.sqlite3")
      db = SQLite3::Database.new(path)
      db.execute("CREATE TABLE runs (id TEXT PRIMARY KEY, goal TEXT, status TEXT, created_at TEXT, updated_at TEXT)")
      db.close

      error = assert_raises(Runs::SupervisedStore::MigrationError) { Runs::SupervisedStore.migrate_legacy!(path) }
      assert_includes error.message, "schema SQLite legado incompleto"
    end
  end
end
