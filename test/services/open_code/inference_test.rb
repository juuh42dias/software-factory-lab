require "test_helper"

class OpenCode::InferenceTest < ActiveSupport::TestCase
  test "allowlist aceita HTTPS em opencode.ai e subdomínios" do
    assert OpenCode::Inference.allowed_base_url?("https://opencode.ai/inference/go/openai/v1")
    assert OpenCode::Inference.allowed_base_url?("https://opencode.ai/inference/openai/v1")
    assert OpenCode::Inference.allowed_base_url?("https://api.opencode.ai/v1")
  end

  test "allowlist rejeita http, hosts externos, userinfo, query e sufixos enganosos" do
    assert_not OpenCode::Inference.allowed_base_url?("http://opencode.ai/inference/go/openai/v1")
    assert_not OpenCode::Inference.allowed_base_url?("https://evil.example/v1")
    assert_not OpenCode::Inference.allowed_base_url?("https://opencode.ai.evil.example/v1")
    assert_not OpenCode::Inference.allowed_base_url?("https://evil-opencode.ai/v1")
    assert_not OpenCode::Inference.allowed_base_url?("https://user:pass@opencode.ai/v1")
    assert_not OpenCode::Inference.allowed_base_url?("https://opencode.ai/v1?redirect=evil")
    assert_not OpenCode::Inference.allowed_base_url?("ftp://opencode.ai/v1")
    assert_not OpenCode::Inference.allowed_base_url?("http://127.0.0.1:11434/v1")
    assert_not OpenCode::Inference.allowed_base_url?("")
    assert_not OpenCode::Inference.allowed_base_url?(nil)
  end

  test "hosts extras só valem quando explicitamente liberados no ambiente" do
    with_env(OpenCode::Inference::EXTRA_HOSTS_ENV => "gateway.local, 127.0.0.1") do
      assert OpenCode::Inference.allowed_base_url?("https://gateway.local/v1")
      assert OpenCode::Inference.allowed_base_url?("http://127.0.0.1:11434/v1")
      assert_not OpenCode::Inference.allowed_base_url?("http://gateway.local/v1"), "HTTP fora de loopback continua proibido"
      assert_not OpenCode::Inference.allowed_base_url?("https://outro.local/v1")
    end
  end

  test "list_models recusa URL fora da allowlist antes de qualquer requisição e sem exigir chave" do
    error = assert_raises(OpenCode::Inference::Error) do
      OpenCode::Inference.list_models(base_url: "https://evil.example/v1", key: "x")
    end
    assert_includes error.message, "não permitida"

    with_env(OpenCode::Inference::KEY_ENV => nil) do
      error = assert_raises(OpenCode::Inference::Error) { OpenCode::Inference.list_models }
      assert_includes error.message, "não está definida"
    end
  end

  test "não expõe nenhum trecho da chave pela interface" do
    key = "oc_sk_#{'a' * 40}wxyz"
    with_env(OpenCode::Inference::KEY_ENV => key) do
      assert OpenCode::Inference.configured?
      assert_not OpenCode::Inference.respond_to?(:masked_key), "a chave nunca deve ter função de exibição parcial"
    end
  end
end
