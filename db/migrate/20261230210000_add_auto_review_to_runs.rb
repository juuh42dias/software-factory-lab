class AddAutoReviewToRuns < ActiveRecord::Migration[8.1]
  def change
    add_column :runs, :kind, :string, null: false, default: "work"
    add_column :runs, :reviewed_run_id, :bigint
    add_column :runs, :verdict, :string
    add_column :runs, :verdict_notes, :text
    add_index :runs, :reviewed_run_id
    add_index :runs, :kind
  end
end
