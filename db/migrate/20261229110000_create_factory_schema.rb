class CreateFactorySchema < ActiveRecord::Migration[8.1]
  def change
    create_table :projects do |t|
      t.string :name, null: false
      t.string :slug, null: false
      t.string :description
      t.string :icon, null: false, default: "folder"
      t.string :color, null: false, default: "#8b93a7"
      t.string :workspace_path
      t.string :repo_url
      t.integer :position, null: false, default: 0

      t.timestamps
    end
    add_index :projects, :slug, unique: true

    create_table :agents do |t|
      t.references :project, null: false, foreign_key: true
      t.string :name, null: false
      t.string :slug, null: false
      t.string :role, null: false, default: "worker"
      t.string :engine, null: false, default: "supervised"
      t.string :opencode_agent
      t.string :model
      t.string :description
      t.string :status, null: false, default: "idle"
      t.datetime :last_active_at
      t.integer :position, null: false, default: 0

      t.timestamps
    end
    add_index :agents, [ :project_id, :slug ], unique: true

    create_table :tasks do |t|
      t.references :project, null: false, foreign_key: true
      t.references :agent, foreign_key: true
      t.string :title, null: false
      t.text :description
      t.text :acceptance_criteria
      t.string :status, null: false, default: "open"
      t.string :priority, null: false, default: "normal"
      t.string :branch
      t.string :base_revision
      t.string :pr_url
      t.string :pr_state
      t.jsonb :pr_checks, null: false, default: []
      t.string :reviewer
      t.text :review_notes
      t.datetime :reviewed_at

      t.timestamps
    end
    add_index :tasks, :status

    create_table :runs do |t|
      t.references :task, null: false, foreign_key: true
      t.references :project, null: false, foreign_key: true
      t.references :agent, null: false, foreign_key: true
      t.string :engine, null: false, default: "supervised"
      t.string :status, null: false, default: "queued"
      t.text :objective, null: false
      t.string :provider, null: false, default: "openai"
      t.string :model
      t.string :base_url
      t.text :result
      t.text :error
      t.string :store_path
      t.string :store_run_id
      t.string :opencode_session_id
      t.string :workspace_path
      t.jsonb :config, null: false, default: {}
      t.jsonb :usage, null: false, default: {}
      t.integer :pid
      t.integer :exit_status
      t.datetime :started_at
      t.datetime :finished_at
      t.integer :duration_ms

      t.timestamps
    end
    add_index :runs, :status

    create_table :run_agents do |t|
      t.references :run, null: false, foreign_key: true
      t.references :agent, foreign_key: true
      t.string :store_agent_id
      t.string :parent_store_agent_id
      t.string :name, null: false
      t.string :role, null: false, default: "worker"
      t.string :status, null: false, default: "pending"
      t.text :task
      t.text :result
      t.text :error
      t.integer :generation, null: false, default: 1
      t.integer :restart_count, null: false, default: 0
      t.integer :step, null: false, default: 0
      t.datetime :started_at
      t.datetime :finished_at

      t.timestamps
    end
    add_index :run_agents, [ :run_id, :store_agent_id ], unique: true, where: "store_agent_id IS NOT NULL"

    create_table :events do |t|
      t.references :project, foreign_key: true
      t.references :task, foreign_key: true
      t.references :run, foreign_key: true
      t.references :run_agent, foreign_key: true
      t.string :source, null: false, default: "factory"
      t.string :store_event_id
      t.string :event_type, null: false
      t.string :agent_name
      t.string :summary
      t.jsonb :payload, null: false, default: {}
      t.text :text
      t.datetime :occurred_at, null: false

      t.timestamps
    end
    add_index :events, [ :run_id, :store_event_id ], unique: true, where: "store_event_id IS NOT NULL"
    add_index :events, [ :task_id, :occurred_at ]
    add_index :events, :occurred_at

    create_table :checks do |t|
      t.references :task, null: false, foreign_key: true
      t.string :name, null: false
      t.string :command, null: false
      t.string :status, null: false, default: "pending"
      t.integer :exit_code
      t.text :output
      t.string :revision
      t.integer :duration_ms
      t.datetime :ran_at

      t.timestamps
    end

    create_table :settings do |t|
      t.string :key, null: false
      t.jsonb :value

      t.timestamps
    end
    add_index :settings, :key, unique: true
  end
end
