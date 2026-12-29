class AddGithubIssueFieldsToTasks < ActiveRecord::Migration[8.1]
  def change
    add_column :tasks, :github_issue_number, :integer
    add_column :tasks, :github_issue_url, :string
    add_column :tasks, :github_issue_state, :string

    add_index :tasks, [ :project_id, :github_issue_number ], unique: true,
              where: "github_issue_number IS NOT NULL", name: "index_tasks_on_project_and_github_issue"
  end
end
