class AddCrewRulesToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :design_principles, :text
    add_column :projects, :project_goals, :text
    add_column :projects, :empirical_research, :text
  end
end
