class CreateRunBatches < ActiveRecord::Migration[8.1]
  def change
    create_table :run_batches do |t|
      t.references :project, null: true, index: true
      t.integer :total_count, null: false, default: 0
      t.timestamps
    end

    create_table :run_batch_items do |t|
      t.references :run_batch, null: false, index: false
      t.references :task, null: false, index: true
      t.references :agent, null: false, index: true
      t.references :run, null: true, index: true
      t.integer :position, null: false, default: 0
      t.string :status, null: false, default: "waiting"
      t.string :note
      t.timestamps
      t.index [ :run_batch_id, :task_id ], unique: true
      t.index [ :run_batch_id, :position ]
      t.index :status
    end
  end
end
