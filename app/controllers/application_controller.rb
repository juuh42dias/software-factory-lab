require "digest"

class ApplicationController < ActionController::Base
  before_action :require_gatekeeper
  before_action :sweep_runs

  helper_method :nav_section, :ai_configured?, :gatekeeper_enabled?

  private

  # Proteção opcional por HTTP Basic (FACTORY_AUTH_USER / FACTORY_AUTH_PASSWORD).
  # Com as duas variáveis definidas, toda a interface exige a senha. A comparação
  # é feita em tempo constante sobre digests SHA-256 para não vazar tamanho/conteúdo.
  def require_gatekeeper
    return unless gatekeeper_enabled?

    authenticated = authenticate_with_http_basic do |given_user, given_password|
      secure_compare(given_user, ENV["FACTORY_AUTH_USER"].to_s) & secure_compare(given_password, ENV["FACTORY_AUTH_PASSWORD"].to_s)
    end
    request_http_basic_authentication("Fábrica Lab") unless authenticated
  end

  def gatekeeper_enabled?
    ENV["FACTORY_AUTH_USER"].present? && ENV["FACTORY_AUTH_PASSWORD"].present?
  end

  def secure_compare(given, expected)
    ActiveSupport::SecurityUtils.secure_compare(Digest::SHA256.hexdigest(given.to_s), Digest::SHA256.hexdigest(expected.to_s))
  end

  def sweep_runs
    return if Rails.env.test?

    Runs::Recovery.sweep!
  end

  def nav_section
    case controller_name
    when "factory" then :factory
    when "board" then :board
    when "tasks", "checks", "runs" then :tasks
    when "dashboard" then :dashboard
    when "settings" then :settings
    when "agents", "projects" then :factory
    end
  end

  def ai_configured?
    OpenCode::Inference.configured?
  end

  def default_reviewer
    Setting.get("default_reviewer").presence || ENV["USER"].presence || "Revisor"
  end
  helper_method :default_reviewer
end
