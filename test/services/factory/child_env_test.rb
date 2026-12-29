require "test_helper"

class Factory::ChildEnvTest < ActiveSupport::TestCase
  test "monta ambiente mínimo sem herdar segredos do processo Rails" do
    with_env(
      "OPENCODE_API_KEY_SELF_AGENT" => "oc_sk_segredo_do_pai",
      "GH_TOKEN" => "ghp_segredo",
      "DATABASE_URL" => "postgres://user:pass@localhost/db"
    ) do
      env = Factory::ChildEnv.base("OPENAI_API_KEY" => "chave-filha", "CI" => "1")

      assert_equal "chave-filha", env["OPENAI_API_KEY"]
      assert_equal "1", env["CI"]
      assert env["PATH"].present?
      assert env.key?("HOME")
      assert_not env.key?("OPENCODE_API_KEY_SELF_AGENT")
      assert_not env.key?("GH_TOKEN")
      assert_not env.key?("DATABASE_URL")
      assert_not env.values.any? { |value| value.to_s.include?("oc_sk_segredo_do_pai") }
    end
  end
end
