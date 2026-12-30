require "test_helper"

class Workspace::BrowserTest < ActiveSupport::TestCase
  setup do
    @root = Dir.mktmpdir("browse-root-")
    @outside = Dir.mktmpdir("browse-outside-")
    FileUtils.mkdir_p(File.join(@root, "alfa"))
    FileUtils.mkdir_p(File.join(@root, "beta", "sub"))
    FileUtils.mkdir_p(File.join(@root, ".oculta"))
    File.write(File.join(@root, "arquivo.txt"), "x")
    git_dir = File.join(@root, "beta", ".git")
    FileUtils.mkdir_p(git_dir)
    File.write(File.join(git_dir, "config"), "[remote \"origin\"]\n\turl = git@github.com:juuh42dias/beta.git\n")
    FileUtils.mkdir_p(File.join(@outside, "fora"))
    File.symlink(File.join(@outside, "fora"), File.join(@root, "atalho-fora"))
    File.symlink(File.join(@root, "alfa"), File.join(@root, "atalho-dentro"))
  end

  teardown do
    FileUtils.remove_entry(@root)
    FileUtils.remove_entry(@outside)
  end

  test "lista raízes configuradas e subpastas visíveis com detecção de git" do
    with_env("FACTORY_BROWSE_ROOTS" => @root) do
      roots = Workspace::Browser.list
      assert_nil roots.path
      assert_equal [ File.realpath(@root) ], roots.entries.map(&:path)

      listing = Workspace::Browser.list(path: File.realpath(@root))
      names = listing.entries.map(&:name)
      assert_equal %w[alfa atalho-dentro beta], names
      assert_not_includes names, ".oculta"
      assert_not_includes names, "arquivo.txt"
      assert_not_includes names, "atalho-fora"

      beta = listing.entries.find { |entry| entry.name == "beta" }
      assert beta.git
      assert_equal "juuh42dias/beta", beta.repository
      assert_nil listing.repository
      assert_equal [ File.basename(File.realpath(@root)) ], listing.crumbs.map { |crumb| crumb[:name] }
      assert_nil listing.parent

      sub = Workspace::Browser.list(path: File.join(File.realpath(@root), "beta", "sub"))
      assert_nil sub.repository
      assert_equal 3, sub.crumbs.size
      assert_equal File.join(File.realpath(@root), "beta"), sub.parent
    end
  end

  test "bloqueia caminho fora das raízes, symlink para fora e pasta inexistente" do
    with_env("FACTORY_BROWSE_ROOTS" => @root) do
      assert_raises(Workspace::Browser::NotAllowed) { Workspace::Browser.list(path: @outside) }
      assert_raises(Workspace::Browser::NotAllowed) { Workspace::Browser.list(path: File.join(@root, "atalho-fora")) }
      assert_raises(Workspace::Browser::NotAllowed) { Workspace::Browser.list(path: "/etc") }
      assert_raises(Workspace::Browser::NotAllowed) { Workspace::Browser.list(path: File.join(@root, "nao-existe")) }
    end
  end

  test "sem raízes existentes informa erro" do
    with_env("FACTORY_BROWSE_ROOTS" => "/caminho/que/nao/existe-factory") do
      assert_raises(Workspace::Browser::NotAllowed) { Workspace::Browser.list }
    end
  end
end
