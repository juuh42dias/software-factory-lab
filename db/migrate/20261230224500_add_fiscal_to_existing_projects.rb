# A estação Testando ganhou o Fiscal de Obras (Q.A.). Projetos que já tinham
# equipe recebem o agente `fiscal` para que o Q.A. rode automaticamente nas
# próximas execuções; projetos sem equipe continuam como estão.
class AddFiscalToExistingProjects < ActiveRecord::Migration[8.1]
  DESCRIPTION = "Fiscal de Obras (Q.A.): testa e revisa o código com ceticismo na estação Testando; pode criar/ajustar testes, não altera código de produção.".freeze

  def up
    model = Setting.get("opencode_model").presence || Setting::DEFAULTS["opencode_model"]
    project_ids = select_values("SELECT DISTINCT project_id FROM agents ORDER BY project_id")
    project_ids.each do |project_id|
      next if select_value("SELECT 1 FROM agents WHERE project_id = #{quote(project_id)} AND opencode_agent = 'fiscal' LIMIT 1")

      slug = "fiscal_de_obras"
      suffix = 1
      while select_value("SELECT 1 FROM agents WHERE project_id = #{quote(project_id)} AND slug = #{quote(slug)} LIMIT 1")
        suffix += 1
        slug = "fiscal_de_obras_#{suffix}"
      end

      now = quote(Time.current)
      execute <<~SQL.squish
        INSERT INTO agents (project_id, name, slug, role, engine, opencode_agent, model, description, status, position, created_at, updated_at)
        VALUES (#{quote(project_id)}, 'Fiscal de Obras', #{quote(slug)}, 'opencode', 'opencode', 'fiscal', #{quote(model)},
                #{quote(DESCRIPTION)}, 'idle', 14, #{now}, #{now})
      SQL
    end
  end

  def down
    execute "DELETE FROM agents WHERE opencode_agent = 'fiscal' AND slug LIKE 'fiscal_de_obras%'"
  end
end
