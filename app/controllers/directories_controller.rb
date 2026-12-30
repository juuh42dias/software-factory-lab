class DirectoriesController < ApplicationController
  # Lista pastas locais (somente leitura) para o seletor de workspace dos projetos.
  # Responde JSON; pastas fora das raízes permitidas retornam 403.
  def index
    listing = Workspace::Browser.list(path: params[:path].presence)
    render json: listing
  rescue Workspace::Browser::NotAllowed => e
    render json: { error: e.message }, status: :forbidden
  end
end
