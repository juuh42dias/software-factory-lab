require "test_helper"

class Factory::StationsTest < ActiveSupport::TestCase
  setup do
    @project = create_project
  end

  test "classifica tarefas nas seis estações do fluxo kanban" do
    planned = create_task(@project, status: "open")
    returned = create_task(@project, status: "changes_requested")
    rejected = create_task(@project, status: "rejected")
    building = create_task(@project, status: "running")
    testing = create_task(@project, status: "testing")
    review = create_task(@project, status: "in_review")
    deploy = create_task(@project, status: "approved")
    done = create_task(@project, status: "deployed")

    stations = Factory::Stations.for(@project.tasks.to_a).index_by { |station| station[:key] }

    assert_equal %w[planned building testing review deploy done], stations.keys
    assert_equal [ planned.id, returned.id, rejected.id ].sort, stations["planned"][:tasks].map(&:id).sort
    assert_equal [ building.id ], stations["building"][:tasks].map(&:id)
    assert_equal [ testing.id ], stations["testing"][:tasks].map(&:id)
    assert_equal [ review.id ], stations["review"][:tasks].map(&:id)
    assert_equal [ deploy.id ], stations["deploy"][:tasks].map(&:id)
    assert_equal [ done.id ], stations["done"][:tasks].map(&:id)
  end

  test "limit restringe os cartões mas mantém o total da estação" do
    5.times { create_task(@project, status: "open") }

    planned = Factory::Stations.for(@project.tasks.to_a, limit: 2).find { |station| station[:key] == "planned" }
    assert_equal 2, planned[:tasks].size
    assert_equal 5, planned[:total]
  end
end
