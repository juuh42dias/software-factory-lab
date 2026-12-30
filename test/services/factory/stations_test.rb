require "test_helper"

class Factory::StationsTest < ActiveSupport::TestCase
  setup do
    @project = create_project
  end

  test "classifica tarefas nas cinco estações e separa revisão pela prova" do
    planned = create_task(@project, status: "open")
    returned = create_task(@project, status: "changes_requested")
    rejected = create_task(@project, status: "rejected")
    building = create_task(@project, status: "running")
    proving = create_task(@project, status: "in_review")
    needs_you = create_task(@project, status: "in_review")
    create_run(needs_you, nil, status: "completed", result: "ok")
    needs_you.checks.create!(name: "ok", command: "true", status: "passed")
    delivered = create_task(@project, status: "approved")

    stations = Factory::Stations.for(@project.tasks.to_a).index_by { |station| station[:key] }

    assert_equal %w[planned building proving needs_you delivered], stations.keys
    assert_equal [ planned.id, returned.id, rejected.id ].sort, stations["planned"][:tasks].map(&:id).sort
    assert_equal [ building.id ], stations["building"][:tasks].map(&:id)
    assert_equal [ proving.id ], stations["proving"][:tasks].map(&:id)
    assert_equal [ needs_you.id ], stations["needs_you"][:tasks].map(&:id)
    assert_equal [ delivered.id ], stations["delivered"][:tasks].map(&:id)
  end

  test "limit restringe os cartões mas mantém o total da estação" do
    5.times { create_task(@project, status: "open") }

    planned = Factory::Stations.for(@project.tasks.to_a, limit: 2).find { |station| station[:key] == "planned" }
    assert_equal 2, planned[:tasks].size
    assert_equal 5, planned[:total]
  end
end
