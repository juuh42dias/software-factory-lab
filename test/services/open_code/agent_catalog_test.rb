require "test_helper"

class OpenCode::AgentCatalogTest < ActiveSupport::TestCase
  test "instala os agentes da equipe de obra e linka a skill impeccable" do
    with_temp_dir do |home|
      skills = File.join(home, "skills-source")
      FileUtils.mkdir_p(File.join(skills, "impeccable"))
      File.write(File.join(skills, "impeccable", "SKILL.md"), "# impeccable")

      result = OpenCode::AgentCatalog.install!(home: home, skills_source: skills)

      assert_equal %w[arquiteto engenheiro fiscal mestre-de-obras pedreiro pintor servente-de-pedreiro], result[:agents]
      assert_equal [ "impeccable" ], result[:skills]
      assert result[:global], "esperava instalar o AGENTS.md global"
      global = File.join(home, "config", "opencode", "AGENTS.md")
      assert File.file?(global), "esperava #{global}"
      assert_includes File.read(global), "AGENTS.md global"
      assert_equal "600", format("%o", File.stat(global).mode & 0o777)
      %w[arquiteto engenheiro fiscal mestre-de-obras pedreiro pintor servente-de-pedreiro].each do |id|
        path = File.join(home, "config", "opencode", "agent", "#{id}.md")
        assert File.file?(path), "esperava #{path}"
        assert_includes File.read(path), "mode:"
        assert_equal "600", format("%o", File.stat(path).mode & 0o777)
      end
      link = File.join(home, "config", "opencode", "skills", "impeccable")
      assert File.symlink?(link)
      assert_equal File.join(skills, "impeccable"), File.readlink(link)
      assert File.file?(File.join(link, "SKILL.md"))

      again = OpenCode::AgentCatalog.install!(home: home, skills_source: skills)
      assert_equal [ "impeccable" ], again[:skills], "reinstalar não deve falhar nem duplicar o link"
      assert File.symlink?(link)
    end
  end

  test "remove o diretório legado agents/ e mantém os agentes em agent/" do
    with_temp_dir do |home|
      legacy = File.join(home, "config", "opencode", "agents")
      FileUtils.mkdir_p(legacy)
      File.write(File.join(legacy, "pintor.md"), "antigo")

      OpenCode::AgentCatalog.install!(home: home, skills_source: File.join(home, "nao-existe"))

      assert_not File.exist?(legacy), "diretório legado agents/ deve ser removido"
      assert File.file?(File.join(home, "config", "opencode", "agent", "pintor.md"))
    end
  end

  test "sem pasta de skills ainda instala os agentes e não quebra" do
    with_temp_dir do |home|
      result = OpenCode::AgentCatalog.install!(home: home, skills_source: File.join(home, "nao-existe"))
      assert_equal 7, result[:agents].size
      assert_equal [], result[:skills]
    end
  end
end
