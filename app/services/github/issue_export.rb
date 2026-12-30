require "open3"
require "json"
require "time"

module Github
  # Exporta as issues de um repositório GitHub (abertas e fechadas) em JSON via gh CLI.
  # É somente leitura no GitHub: útil para arquivar o backlog ou analisar fora do GitHub.
  class IssueExport
    class Error < StandardError; end

    FIELDS = "number,title,body,state,stateReason,labels,assignees,author,url,createdAt,updatedAt,closedAt".freeze
    DEFAULT_LIMIT = 200

    Result = Struct.new(:project, :issues, :exported_at, keyword_init: true) do
      def filename = "issues-#{project.slug}-#{exported_at.strftime('%Y%m%d-%H%M')}.json"

      def summary = "GitHub · #{project.name}: #{issues.size} issue(s) exportada(s) de #{project.github_repo}."

      def payload
        {
          "project" => {
            "name" => project.name,
            "slug" => project.slug,
            "repository" => project.github_repo,
            "url" => project.github_issues_url
          },
          "exported_at" => exported_at.iso8601,
          "repository" => project.github_repo,
          "count" => issues.size,
          "issues" => issues
        }
      end

      def to_json(*_args) = JSON.pretty_generate(payload)
    end

    def self.call(project, limit: DEFAULT_LIMIT, gh: nil)
      new(project, limit: limit, gh: gh).call
    end

    def initialize(project, limit: DEFAULT_LIMIT, gh: nil)
      @project = project
      @limit = limit
      @gh = gh || method(:run_gh)
    end

    def call
      repo = @project.github_repo
      raise Error, "O projeto #{@project.name} não tem um repositório GitHub configurado." if repo.blank?

      stdout, stderr, status = @gh.call(
        [ "issue", "list", "--repo", repo, "--state", "all", "--limit", @limit.to_s, "--json", FIELDS ]
      )
      raise Error, stderr.to_s.strip.presence || "gh issue list falhou (código #{status.exitstatus})." unless status.success?

      issues = JSON.parse(stdout)
      raise Error, "Resposta inesperada do gh CLI." unless issues.is_a?(Array)

      Result.new(project: @project, issues: issues, exported_at: Time.current)
    rescue JSON::ParserError
      raise Error, "Resposta inesperada do gh CLI."
    rescue Errno::ENOENT
      raise Error, "gh CLI não encontrado no PATH desta máquina."
    end

    private

    def run_gh(args)
      Open3.capture3(Factory::ChildEnv.base, "gh", *args, unsetenv_others: true)
    end
  end
end
