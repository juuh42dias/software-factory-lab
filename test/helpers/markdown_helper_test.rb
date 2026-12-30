require "test_helper"

class MarkdownHelperTest < ActionView::TestCase
  test "renderiza parágrafos, ênfase, código, listas e checklist" do
    html = render_markdown("**Feito** em `app/menu.js`\n\n- um\n- [x] dois\n\n```ruby\nputs 1\n```")

    assert_includes html, "<strong>Feito</strong>"
    assert_includes html, "<code>app/menu.js</code>"
    assert_includes html, "<li>um</li>"
    assert_includes html, '<input type="checkbox" disabled checked'
    assert_includes html, "<pre><code>puts 1</code></pre>"
  end

  test "escapa HTML cru e só aceita links http(s)" do
    html = render_markdown(%(<script>alert(1)</script> [x](javascript:alert(1)) [ok](https://example.com/a?b=1&c=2)))

    assert_not_includes html, "<script>"
    assert_includes html, "&lt;script&gt;"
    assert_not_includes html, 'href="javascript:'
    assert_includes html, 'href="https://example.com/a?b=1&amp;c=2"'
    assert_includes html, 'rel="noopener noreferrer"'
  end

  test "fecha bloco de código sem crase de fechamento" do
    html = render_markdown("```sh\nbin/rails test")

    assert_includes html, "<pre><code>bin/rails test</code></pre>"
  end
end
