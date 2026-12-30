Rails.application.routes.draw do
  root "board#index"

  get "trabalho", to: "board#index", as: :board
  post "trabalho/executar-todos", to: "board#execute_all", as: :execute_all_board
  get "quadro", to: redirect("/trabalho")
  get "equipe", to: "factory#show", as: :factory
  get "equipe/arvore", to: "factory#tree", as: :tree_factory
  get "fabrica", to: redirect("/equipe")
  get "fabrica/arvore", to: redirect("/equipe/arvore")
  get "diretorios", to: "directories#index", as: :directories

  resources :projects, param: :slug, only: %i[new create show edit update] do
    member do
      post :import_issues
      get :export_issues
      post :clone_repo
      post :pull_repo
    end
    resources :agents, only: %i[new create]
  end

  get "agentes/novo", to: "agents#new", as: :new_agent
  resources :agents, only: %i[show edit update] do
    resources :runs, only: :create
  end

  resources :tasks do
    collection { post :import_issues }
    member do
      get :panel
      post :review
      post :sync_pr
      post :run_checks
      post :move
      post :deploy
      post :advance
      post :publish_issue
    end
    resources :runs, only: :create
    resources :checks, only: %i[create destroy] do
      member { post :run }
    end
  end

  resources :runs, only: %i[show] do
    member do
      get :panel
      post :interrupt
      post :resume
      post :retry
    end
  end

  get "painel", to: "dashboard#show", as: :dashboard

  get "ajustes", to: "settings#show", as: :settings
  patch "ajustes", to: "settings#update"
  post "ajustes/testar-conexao", to: "settings#test_connection", as: :test_connection_settings
  post "ajustes/servidor-opencode", to: "settings#opencode_server", as: :opencode_server_settings

  get "up" => "rails/health#show", as: :rails_health_check
end
