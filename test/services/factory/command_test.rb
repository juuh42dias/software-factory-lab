require "test_helper"
require "rbconfig"

class Factory::CommandTest < ActiveSupport::TestCase
  test "executa argv sem shell e captura saída e código" do
    result = Factory::Command.run("sh", "-c", "echo ola; echo erro >&2; exit 3")

    assert_equal 3, result.exit_code
    assert_includes result.stdout, "ola"
    assert_includes result.stderr, "erro"
    assert_not result.success?
    assert_includes result.output, "ola"
  end

  test "não herda segredos do processo Rails" do
    with_env("FACTORY_TEST_SECRET" => "super-segredo") do
      result = Factory::Command.run("sh", "-c", 'printf "%s" "${FACTORY_TEST_SECRET:-vazio}"')

      assert_equal "vazio", result.stdout
      assert_not_includes result.output, "super-segredo"
    end
  end

  test "argumentos não passam por interpretação de shell" do
    result = Factory::Command.run("printf", "%s", "; echo invadido")

    assert_equal "; echo invadido", result.stdout
  end

  test "encerra com timeout e devolve erro claro para comando inexistente" do
    timed = Factory::Command.run("sh", "-c", "sleep 5", timeout: 1)
    assert timed.timed_out
    assert_not timed.success?

    missing = Factory::Command.run("comando-que-nao-existe-factory")
    assert_not missing.success?
    assert_includes missing.error, "Comando não encontrado"
  end

  test "devolve stdout e stderr como UTF-8 para preservar acentos" do
    result = Factory::Command.run(RbConfig.ruby, "-e", "STDOUT.write('Corrige o rodapé — ação'); STDERR.write('erro: café')")

    assert result.success?
    assert_equal Encoding::UTF_8, result.stdout.encoding
    assert_equal Encoding::UTF_8, result.stderr.encoding
    assert_equal "Corrige o rodapé — ação", result.stdout
    assert_equal "erro: café", result.stderr
    assert_equal "Commit: Corrige o rodapé — ação", "Commit: #{result.stdout}"
  end

  test "limita a saída ao máximo de bytes configurado" do
    result = Factory::Command.run(RbConfig.ruby, "-e", "print 'a' * 500", max_output_bytes: 100)

    assert result.success?
    assert_equal 100, result.stdout.bytesize
  end
end
