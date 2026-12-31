# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_31_090000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "agents", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.string "role", default: "worker", null: false
    t.string "engine", default: "supervised", null: false
    t.string "opencode_agent"
    t.string "model"
    t.string "description"
    t.string "status", default: "idle", null: false
    t.datetime "last_active_at"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "slug"], name: "index_agents_on_project_id_and_slug", unique: true
    t.index ["project_id"], name: "index_agents_on_project_id"
  end

  create_table "checks", force: :cascade do |t|
    t.bigint "task_id", null: false
    t.string "name", null: false
    t.string "command", null: false
    t.string "status", default: "pending", null: false
    t.integer "exit_code"
    t.text "output"
    t.string "revision"
    t.integer "duration_ms"
    t.datetime "ran_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["task_id"], name: "index_checks_on_task_id"
  end

  create_table "events", force: :cascade do |t|
    t.bigint "project_id"
    t.bigint "task_id"
    t.bigint "run_id"
    t.bigint "run_agent_id"
    t.string "source", default: "factory", null: false
    t.string "store_event_id"
    t.string "event_type", null: false
    t.string "agent_name"
    t.string "summary"
    t.jsonb "payload", default: {}, null: false
    t.text "text"
    t.datetime "occurred_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["occurred_at"], name: "index_events_on_occurred_at"
    t.index ["project_id"], name: "index_events_on_project_id"
    t.index ["run_agent_id"], name: "index_events_on_run_agent_id"
    t.index ["run_id", "store_event_id"], name: "index_events_on_run_id_and_store_event_id", unique: true, where: "(store_event_id IS NOT NULL)"
    t.index ["run_id"], name: "index_events_on_run_id"
    t.index ["task_id", "occurred_at"], name: "index_events_on_task_id_and_occurred_at"
    t.index ["task_id"], name: "index_events_on_task_id"
  end

  create_table "projects", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.string "description"
    t.string "icon", default: "folder", null: false
    t.string "color", default: "#8b93a7", null: false
    t.string "workspace_path"
    t.string "repo_url"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "design_principles"
    t.text "project_goals"
    t.text "empirical_research"
    t.string "deploy_command"
    t.index ["slug"], name: "index_projects_on_slug", unique: true
  end

  create_table "run_agents", force: :cascade do |t|
    t.bigint "run_id", null: false
    t.bigint "agent_id"
    t.string "store_agent_id"
    t.string "parent_store_agent_id"
    t.string "name", null: false
    t.string "role", default: "worker", null: false
    t.string "status", default: "pending", null: false
    t.text "task"
    t.text "result"
    t.text "error"
    t.integer "generation", default: 1, null: false
    t.integer "restart_count", default: 0, null: false
    t.integer "step", default: 0, null: false
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["agent_id"], name: "index_run_agents_on_agent_id"
    t.index ["run_id", "store_agent_id"], name: "index_run_agents_on_run_id_and_store_agent_id", unique: true, where: "(store_agent_id IS NOT NULL)"
    t.index ["run_id"], name: "index_run_agents_on_run_id"
  end

  create_table "run_batch_items", force: :cascade do |t|
    t.bigint "run_batch_id", null: false
    t.bigint "task_id", null: false
    t.bigint "agent_id", null: false
    t.bigint "run_id"
    t.integer "position", default: 0, null: false
    t.string "status", default: "waiting", null: false
    t.string "note"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["agent_id"], name: "index_run_batch_items_on_agent_id"
    t.index ["run_batch_id", "position"], name: "index_run_batch_items_on_run_batch_id_and_position"
    t.index ["run_batch_id", "task_id"], name: "index_run_batch_items_on_run_batch_id_and_task_id", unique: true
    t.index ["run_id"], name: "index_run_batch_items_on_run_id"
    t.index ["status"], name: "index_run_batch_items_on_status"
    t.index ["task_id"], name: "index_run_batch_items_on_task_id"
    t.index ["task_id"], name: "index_run_batch_items_on_waiting_task_id", unique: true, where: "((status)::text = 'waiting'::text)"
  end

  create_table "run_batches", force: :cascade do |t|
    t.bigint "project_id"
    t.integer "total_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id"], name: "index_run_batches_on_project_id"
  end

  create_table "runs", force: :cascade do |t|
    t.bigint "task_id", null: false
    t.bigint "project_id", null: false
    t.bigint "agent_id", null: false
    t.string "engine", default: "supervised", null: false
    t.string "status", default: "queued", null: false
    t.text "objective", null: false
    t.string "provider", default: "openai", null: false
    t.string "model"
    t.string "base_url"
    t.text "result"
    t.text "error"
    t.string "store_path"
    t.string "store_run_id"
    t.string "opencode_session_id"
    t.string "workspace_path"
    t.jsonb "config", default: {}, null: false
    t.jsonb "usage", default: {}, null: false
    t.integer "pid"
    t.integer "exit_status"
    t.datetime "started_at"
    t.datetime "finished_at"
    t.integer "duration_ms"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "kind", default: "work", null: false
    t.bigint "reviewed_run_id"
    t.string "verdict"
    t.text "verdict_notes"
    t.index ["agent_id"], name: "index_runs_on_agent_id"
    t.index ["kind"], name: "index_runs_on_kind"
    t.index ["project_id"], name: "index_runs_on_project_id"
    t.index ["reviewed_run_id"], name: "index_runs_on_reviewed_run_id"
    t.index ["status"], name: "index_runs_on_status"
    t.index ["task_id"], name: "index_runs_on_task_id"
  end

  create_table "settings", force: :cascade do |t|
    t.string "key", null: false
    t.jsonb "value"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_settings_on_key", unique: true
  end

  create_table "tasks", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.bigint "agent_id"
    t.string "title", null: false
    t.text "description"
    t.text "acceptance_criteria"
    t.string "status", default: "open", null: false
    t.string "priority", default: "normal", null: false
    t.string "branch"
    t.string "base_revision"
    t.string "pr_url"
    t.string "pr_state"
    t.jsonb "pr_checks", default: [], null: false
    t.string "reviewer"
    t.text "review_notes"
    t.datetime "reviewed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "github_issue_number"
    t.string "github_issue_url"
    t.string "github_issue_state"
    t.string "deploy_status"
    t.text "deploy_output"
    t.datetime "deployed_at"
    t.index ["agent_id"], name: "index_tasks_on_agent_id"
    t.index ["project_id", "github_issue_number"], name: "index_tasks_on_project_and_github_issue", unique: true, where: "(github_issue_number IS NOT NULL)"
    t.index ["project_id"], name: "index_tasks_on_project_id"
    t.index ["status"], name: "index_tasks_on_status"
  end

  add_foreign_key "agents", "projects"
  add_foreign_key "checks", "tasks"
  add_foreign_key "events", "projects"
  add_foreign_key "events", "run_agents"
  add_foreign_key "events", "runs"
  add_foreign_key "events", "tasks"
  add_foreign_key "run_agents", "agents"
  add_foreign_key "run_agents", "runs"
  add_foreign_key "runs", "agents"
  add_foreign_key "runs", "projects"
  add_foreign_key "runs", "tasks"
  add_foreign_key "tasks", "agents"
  add_foreign_key "tasks", "projects"
end
