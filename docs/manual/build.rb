#!/usr/bin/env ruby
# frozen_string_literal: true

# Monta public/docs/arquitetura.html a partir das partes em docs/manual/.
# Embute fontes (app/assets/fonts) e capturas (docs/manual/img/*.webp) como
# data URIs para que o manual seja um único arquivo, offline e sem CDN.
#
# Uso: ruby docs/manual/build.rb

require "base64"

ROOT = File.expand_path("../..", __dir__)
MANUAL = File.join(ROOT, "docs", "manual")
OUTPUT = File.join(ROOT, "public", "docs", "arquitetura.html")
PARTS = %w[00-head.html 01-capa.html 02-arquitetura.html 03-decisoes.html 04-prova.html].freeze

FONTS = {
  "geist-latin" => File.join(ROOT, "app", "assets", "fonts", "geist-latin.woff2"),
  "geist-mono-latin" => File.join(ROOT, "app", "assets", "fonts", "geist-mono-latin.woff2"),
  "barlow-condensed-600" => File.join(ROOT, "app", "assets", "fonts", "barlow-condensed-600.woff2"),
  "barlow-condensed-700" => File.join(ROOT, "app", "assets", "fonts", "barlow-condensed-700.woff2")
}.freeze

template = PARTS.map { |name| File.read(File.join(MANUAL, name)) }.join

missing = []
embedded = Hash.new(0)

html = template.gsub(/\{\{([A-Z]+):([a-z0-9-]+)\}\}/) do
  kind = Regexp.last_match(1)
  name = Regexp.last_match(2)

  case kind
  when "FONT"
    path = FONTS[name]
    unless path && File.exist?(path)
      missing << "#{kind}:#{name}"
      next ""
    end
    embedded[:fonts] += File.size(path)
    "data:font/woff2;base64,#{Base64.strict_encode64(File.binread(path))}"
  when "IMG"
    path = File.join(MANUAL, "img", "#{name}.webp")
    unless File.exist?(path)
      missing << "#{kind}:#{name}"
      next ""
    end
    embedded[:images] += File.size(path)
    "data:image/webp;base64,#{Base64.strict_encode64(File.binread(path))}"
  else
    missing << "#{kind}:#{name}"
    ""
  end
end

abort "Tokens sem arquivo correspondente: #{missing.uniq.join(', ')}" if missing.any?

File.write(OUTPUT, html)
puts format("ok: %s (%.0f KB)", OUTPUT.delete_prefix("#{ROOT}/"), html.bytesize / 1024.0)
puts format("   fontes embutidas: %.0f KB · imagens embutidas: %.0f KB",
            embedded[:fonts] / 1024.0, embedded[:images] / 1024.0)
