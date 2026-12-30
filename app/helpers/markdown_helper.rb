module MarkdownHelper
  # Markdown mínimo para descrições de tarefas e resultados de execução.
  # Todo o texto é escapado antes da formatação e só links http(s) são aceitos,
  # então nada de HTML cru vindo do modelo ou de um agente chega ao navegador.
  def render_markdown(text)
    return "".html_safe if text.blank?

    lines = text.to_s.gsub("\r\n", "\n").gsub("\r", "\n").split("\n", -1)
    html = +""
    list = nil
    code = nil

    close_list = lambda do
      if list
        html << (list == "ol" ? "</ol>" : "</ul>")
        list = nil
      end
    end

    lines.each do |line|
      if line.match?(/\A```/)
        close_list.call
        if code
          html << "<pre><code>#{ERB::Util.html_escape(code.join("\n"))}</code></pre>"
          code = nil
        else
          code = []
        end
        next
      end

      if code
        code << line
        next
      end

      if line.strip.empty?
        close_list.call
      elsif (heading = line.match(/\A\s{0,3}(\#{1,4})\s+(.+?)\s*#*\s*\z/))
        close_list.call
        tag = heading[1].length <= 2 ? "h3" : "h4"
        html << "<#{tag}>#{inline_markdown(heading[2])}</#{tag}>"
      elsif (item = line.match(/\A\s*[-*]\s+\[([ xX])\]\s+(.+)\z/))
        close_list.call unless list == "check"
        html << '<ul class="md-checklist">' unless list == "check"
        list = "check"
        checked = item[1].strip.casecmp?("x")
        html << %(<li><input type="checkbox" disabled#{' checked' if checked} aria-hidden="true"><span>#{inline_markdown(item[2])}</span></li>)
      elsif (item = line.match(/\A\s*[-*•]\s+(.+)\z/))
        close_list.call unless list == "ul"
        html << "<ul>" unless list == "ul"
        list = "ul"
        html << "<li>#{inline_markdown(item[1])}</li>"
      elsif (item = line.match(/\A\s*\d+[.)]\s+(.+)\z/))
        close_list.call unless list == "ol"
        html << "<ol>" unless list == "ol"
        list = "ol"
        html << "<li>#{inline_markdown(item[1])}</li>"
      else
        close_list.call
        html << "<p>#{inline_markdown(line)}</p>"
      end
    end

    close_list.call
    html << "<pre><code>#{ERB::Util.html_escape(code.join("\n"))}</code></pre>" if code
    html.html_safe
  end

  private

  def inline_markdown(line)
    escaped = ERB::Util.html_escape(line.to_s)
    escaped = escaped.gsub(/`([^`]+)`/) { "<code>#{Regexp.last_match(1)}</code>" }
    escaped = escaped.gsub(/\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/) do
      %(<a href="#{Regexp.last_match(2)}" target="_blank" rel="noopener noreferrer">#{Regexp.last_match(1)}</a>)
    end
    escaped = escaped.gsub(/\*\*([^*]+?)\*\*/) { "<strong>#{Regexp.last_match(1)}</strong>" }
    escaped.gsub(/(?<!\*)\*([^*\s][^*]*?)\*(?!\*)/) { "<em>#{Regexp.last_match(1)}</em>" }
  end
end
