ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    include ActiveJob::TestHelper

    # Helpers de fábrica de dados para os testes.
    def create_project(overrides = {})
      slug = overrides[:slug] || "projeto-#{SecureRandom.hex(3)}"
      Project.create!({ name: "Projeto #{slug}", slug: slug, icon: "folder", color: "#6f8cff" }.merge(overrides))
    end

    def create_leader(project, overrides = {})
      Agent.create!({ project: project, name: "Líder", role: "leader", engine: "supervised", model: "deepseek-v4.1-flash" }.merge(overrides))
    end

    def create_opencode_agent(project, overrides = {})
      Agent.create!(
        { project: project, name: "OpenCode Build", role: "opencode", engine: "opencode",
          opencode_agent: "build", model: "opencode/deepseek-v4.1-flash-free" }.merge(overrides)
      )
    end

    def create_fiscal_agent(project, overrides = {})
      create_opencode_agent(project, { name: "Fiscal de Obras", opencode_agent: "fiscal", slug: "fiscal_de_obras" }.merge(overrides))
    end

    def create_task(project, overrides = {})
      Task.create!(
        { project: project, title: "Tarefa de teste", description: "Descrição da tarefa",
          acceptance_criteria: "Critério um\nCritério dois", status: "open", priority: "normal" }.merge(overrides)
      )
    end

    def create_run(task, agent = nil, overrides = {})
      agent ||= task.project.leader || create_leader(task.project)
      Run.create!(
        { task: task, project: task.project, agent: agent, engine: agent.engine, status: "queued",
          objective: "Objetivo de teste", provider: agent.opencode? ? "opencode" : "mock", model: "simulação",
          base_url: nil, config: {} }.merge(overrides)
      )
    end

    # Substitui um método (de classe/módulo ou instância) por um callable durante o bloco e restaura depois.
    def stub_method(object, method_name, replacement)
      original = object.method(method_name)
      object.define_singleton_method(method_name) { |*args, **kwargs| replacement.call(*args, **kwargs) }
      yield
    ensure
      object.define_singleton_method(method_name, original)
    end

    def with_env(overrides)
      saved = overrides.keys.index_with { |key| ENV[key] }
      overrides.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
      yield
    ensure
      saved.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    end

    def with_temp_dir
      dir = Dir.mktmpdir("factory-test-")
      yield dir
    ensure
      FileUtils.remove_entry(dir) if dir && Dir.exist?(dir)
    end
  end
end
