require "test_helper"

class Workspace::DiffTest < ActiveSupport::TestCase
  IDENTITY = {
    "GIT_AUTHOR_NAME" => "Teste", "GIT_AUTHOR_EMAIL" => "teste@example.com",
    "GIT_COMMITTER_NAME" => "Teste", "GIT_COMMITTER_EMAIL" => "teste@example.com"
  }.freeze

  def git(dir, *args, env: {})
    system(env, "git", "-C", dir, *args, out: File::NULL, err: File::NULL)
  end

  def init_repo(dir, files: { "app.txt" => "linha um\nlinha dois\n" })
    assert git(dir, "init", "-q")
    files.each { |name, content| File.write(File.join(dir, name), content) }
    assert git(dir, "add", ".")
    assert git(dir, "commit", "-q", "-m", "Base", env: IDENTITY)
  end

  test "lê alterações rastreadas com contagens, hunks e linhas, e lista novos arquivos" do
    with_temp_dir do |dir|
      init_repo(dir)
      File.write(File.join(dir, "app.txt"), "linha um\nalterada <b>\nlinha três\n")
      File.write(File.join(dir, "novo.txt"), "novo\n")
      project = create_project(workspace_path: dir)

      result = Workspace::Diff.call(project)

      assert result.available?
      assert_not result.clean?
      assert_equal [ "app.txt" ], result.files.map(&:path)
      change = result.files.first
      assert_equal 2, change.additions
      assert_equal 1, change.deletions
      assert_includes change.lines.map(&:first), :hunk
      assert_includes change.lines, [ :add, "+alterada <b>" ]
      assert_includes change.lines, [ :del, "-linha dois" ]
      assert_equal 2, result.additions
      assert_equal 1, result.deletions
      assert_equal [ "novo.txt" ], result.untracked
      assert_not result.truncated
    end
  end

  test "workspace limpo, pasta sem git e pasta inexistente" do
    with_temp_dir do |dir|
      init_repo(dir)
      limpo = Workspace::Diff.call(create_project(workspace_path: dir))
      assert limpo.available?
      assert limpo.clean?
      assert_empty limpo.files
      assert_empty limpo.untracked

      sem_git = File.join(dir, "sem-git").tap { |path| FileUtils.mkdir_p(path) }
      fora = Workspace::Diff.call(create_project(workspace_path: sem_git))
      assert_not fora.available?
      assert_not fora.any?

      inexistente = Workspace::Diff.call(create_project(workspace_path: File.join(dir, "nao-existe")))
      assert_not inexistente.available?
    end
  end

  test "trunca diff grande sem estourar a página e sinaliza o corte" do
    with_temp_dir do |dir|
      init_repo(dir, files: { "grande.txt" => "cabecalho\n" })
      File.write(File.join(dir, "grande.txt"), (1..3000).map { |i| "linha nova #{i} com algum texto para ocupar espaco" }.join("\n") + "\n")
      project = create_project(workspace_path: dir)

      result = Workspace::Diff.call(project)

      assert result.available?
      assert result.truncated
      assert result.files.first.truncated
      bytes = result.files.first.lines.sum { |_, text| text.bytesize }
      assert_operator bytes, :<=, Workspace::Diff::MAX_DIFF_BYTES
    end
  end
end
