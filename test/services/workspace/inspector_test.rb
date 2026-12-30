require "test_helper"

class Workspace::InspectorTest < ActiveSupport::TestCase
  def result(stdout: "", exit_code: 0)
    Factory::Command::Result.new(stdout: stdout, stderr: "", exit_code: exit_code, timed_out: false, error: nil)
  end

  test "descreve pasta inexistente, vazia e pasta sem git" do
    with_temp_dir do |dir|
      missing = create_project(workspace_path: File.join(dir, "nao-existe"))
      status = Workspace::Inspector.call(missing)
      assert_not status.exists?
      assert_not status.git?
      assert status.clonable?

      empty = create_project(workspace_path: File.join(dir, "vazia").tap { |path| FileUtils.mkdir_p(path) })
      status = Workspace::Inspector.call(empty)
      assert status.exists?
      assert status.empty?
      assert_not status.git?
      assert status.clonable?

      folder = File.join(dir, "com-arquivo").tap { |path| FileUtils.mkdir_p(path) }
      File.write(File.join(folder, "README.md"), "oi")
      status = Workspace::Inspector.call(create_project(workspace_path: folder))
      assert status.exists?
      assert_not status.git?
      assert_not status.clonable?
    end
  end

  test "lê branch, commit e estado sujo de um repositório git" do
    with_temp_dir do |dir|
      FileUtils.mkdir_p(File.join(dir, ".git"))
      project = create_project(workspace_path: dir)
      outputs = {
        "rev-parse" => result(stdout: "main\n"),
        "log" => result(stdout: "Corrige o rodapé\n"),
        "status" => result(stdout: " M README.md\n")
      }
      runner = lambda do |args|
        if args.first == "rev-parse" && args.include?("--short")
          result(stdout: "abc1234\n")
        else
          outputs.fetch(args.first)
        end
      end

      status = Workspace::Inspector.call(project, runner: runner)
      assert status.git?
      assert_equal "main", status.branch
      assert_equal "abc1234", status.revision
      assert_equal "Corrige o rodapé", status.commit_subject
      assert status.dirty?
      assert_not status.clonable?
    end
  end

  test "normaliza assunto de commit com acentos vindo em bytes para UTF-8" do
    with_temp_dir do |dir|
      FileUtils.mkdir_p(File.join(dir, ".git"))
      project = create_project(workspace_path: dir)
      runner = lambda do |args|
        case args.first
        when "rev-parse" then result(stdout: args.include?("--short") ? "abc1234\n" : "main\n")
        when "log" then result(stdout: "Corrige o rodapé — ação\n".b)
        else result(stdout: "")
        end
      end

      status = Workspace::Inspector.call(project, runner: runner)
      assert_equal Encoding::UTF_8, status.commit_subject.encoding
      assert_equal "Corrige o rodapé — ação", status.commit_subject
      assert_includes "Último commit: #{status.commit_subject}", "rodapé"
    end
  end
end
