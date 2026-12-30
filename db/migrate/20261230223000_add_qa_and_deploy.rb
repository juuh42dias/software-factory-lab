class AddQaAndDeploy < ActiveRecord::Migration[8.1]
  def change
    add_column :tasks, :deploy_status, :string
    add_column :tasks, :deploy_output, :text
    add_column :tasks, :deployed_at, :datetime
    add_column :projects, :deploy_command, :string
  end
end
