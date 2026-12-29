# Política de Segurança de Conteúdo (CSP) da Fábrica Lab.
# - Scripts só do próprio domínio + nonce por requisição (importmap-rails aplica o nonce
#   automaticamente nos scripts inline que gera).
# - Estilos inline são permitidos porque a interface usa atributos style para cores de
#   projeto e barras de gráfico (sem HTML/JS injetado).
# - Nenhum recurso externo é carregado pela aplicação (fontes e ícones são locais).
Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src     :self
    policy.base_uri        :self
    policy.object_src      :none
    policy.script_src      :self
    policy.style_src       :self, :unsafe_inline
    policy.img_src         :self, :data
    policy.font_src        :self, :data
    policy.connect_src     :self
    policy.form_action     :self
    policy.frame_ancestors :none
  end

  config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src]
end
