module IconHelper
  # Ícones SVG autorais (traço 24x24, cantos arredondados, sem dependências externas).
  ICONS = {
    "factory" => '<path d="M3 21h18"/><path d="M5 21V10l5 3v-3l5 3V5h4v16"/><path d="M8 17h1.2M12 17h1.2M16 17h1.2"/>',
    "chat" => '<path d="M4 5h16a1 1 0 0 1 1 1v9.5a1 1 0 0 1-1 1H9.5L5 20.5v-4H4a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1Z"/><path d="M8 9.5h8M8 13h5"/>',
    "branch" => '<circle cx="6" cy="5" r="2.2"/><circle cx="6" cy="19" r="2.2"/><circle cx="18" cy="8" r="2.2"/><path d="M6 7.2v9.6M18 10.2c0 3.1-2.2 4.2-5.4 4.2H9"/>',
    "chart" => '<path d="M4 20V11M10 20V4M16 20v-6M22 20H2"/>',
    "gear" => '<circle cx="12" cy="12" r="3.2"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.9l.1.1a2 2 0 1 1-2.9 2.9l-.1-.1a1.7 1.7 0 0 0-1.9-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.9.3l-.1.1a2 2 0 1 1-2.9-2.9l.1-.1a1.7 1.7 0 0 0 .3-1.9 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.9l-.1-.1a2 2 0 1 1 2.9-2.9l.1.1a1.7 1.7 0 0 0 1.9.3h.1a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.9-.3l.1-.1a2 2 0 1 1 2.9 2.9l-.1.1a1.7 1.7 0 0 0-.3 1.9v.1a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1Z"/>',
    "plus" => '<path d="M12 5v14M5 12h14"/>',
    "search" => '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.6-3.6"/>',
    "chevron-down" => '<path d="m6 9 6 6 6-6"/>',
    "chevron-right" => '<path d="m9 6 6 6-6 6"/>',
    "x" => '<path d="M6 6l12 12M18 6 6 18"/>',
    "check" => '<path d="m5 12.5 4.5 4.5L19 7.5"/>',
    "check-circle" => '<circle cx="12" cy="12" r="9"/><path d="m8 12.3 2.8 2.8L16.2 9"/>',
    "x-circle" => '<circle cx="12" cy="12" r="9"/><path d="m9 9 6 6M15 9l-6 6"/>',
    "alert-triangle" => '<path d="M12 4 2.8 19.5h18.4L12 4Z"/><path d="M12 10v4.2M12 17.3v.2"/>',
    "asterisk" => '<path d="M12 3v18M4.2 7.5l15.6 9M19.8 7.5l-15.6 9M3.5 12h17"/>',
    "crown" => '<path d="M3 7.5 7.4 11 12 4.5 16.6 11 21 7.5 19.2 19H4.8L3 7.5Z"/>',
    "clock" => '<circle cx="12" cy="12" r="9"/><path d="M12 7.5V12l3.2 2"/>',
    "play" => '<path d="M8 5.5v13l10.5-6.5L8 5.5Z"/>',
    "stop" => '<rect x="6" y="6" width="12" height="12" rx="2"/>',
    "rotate" => '<path d="M20 11a8 8 0 0 0-14.3-4.2L4 8.5M4 4v4.5h4.5M4 13a8 8 0 0 0 14.3 4.2L20 15.5M20 20v-4.5h-4.5"/>',
    "trash" => '<path d="M4 7h16M9.5 7V4.5h5V7M6.5 7l.9 12.5h9.2L17.5 7M10 11v5M14 11v5"/>',
    "arrow-left" => '<path d="M19 12H5M11 6l-6 6 6 6"/>',
    "arrow-up-right" => '<path d="M7 17 17 7M8.5 7H17v8.5"/>',
    "external" => '<path d="M14 4h6v6M20 4l-9 9M18 14v4.5a1.5 1.5 0 0 1-1.5 1.5h-11A1.5 1.5 0 0 1 4 18.5v-11A1.5 1.5 0 0 1 5.5 6H10"/>',
    "refresh" => '<path d="M20 11a8 8 0 0 0-14.3-4.2L4 8.5M4 4v4.5h4.5M4 13a8 8 0 0 0 14.3 4.2L20 15.5M20 20v-4.5h-4.5"/>',
    "folder" => '<path d="M3.5 7.5A1.5 1.5 0 0 1 5 6h4.2l2 2.2H19a1.5 1.5 0 0 1 1.5 1.5v8.8A1.5 1.5 0 0 1 19 20H5a1.5 1.5 0 0 1-1.5-1.5v-11Z"/>',
    "sparkles" => '<path d="M10.5 3.5 12 8.6l5.1 1.5L12 11.6l-1.5 5.1L9 11.6 3.9 10.1 9 8.6l1.5-5.1ZM18.5 14.5l.8 2.2 2.2.8-2.2.8-.8 2.2-.8-2.2-2.2-.8 2.2-.8.8-2.2Z"/>',
    "layout" => '<rect x="3.5" y="4.5" width="17" height="15" rx="2"/><path d="M3.5 9.5h17M9.5 9.5v10"/>',
    "cart" => '<circle cx="9.5" cy="19" r="1.4"/><circle cx="17" cy="19" r="1.4"/><path d="M3 4.5h2.3l2.4 10.2h10l1.8-7.2H6.4"/>',
    "rocket" => '<path d="M12 3.5c3.2 1.4 5.5 4.6 5.5 8.8l-2.6 4.2H9.1l-2.6-4.2c0-4.2 2.3-7.4 5.5-8.8Z"/><circle cx="12" cy="10" r="1.8"/><path d="M9.1 16.5 7 19.8l3.3-.8M14.9 16.5l2.1 3.3-3.3-.8"/>',
    "bot" => '<rect x="4.5" y="8" width="15" height="11" rx="2.5"/><path d="M12 4.5V8M9 13v1.6M15 13v1.6M2.5 12.5v2.5M21.5 12.5v2.5"/><circle cx="12" cy="3.5" r="1"/>',
    "layers" => '<path d="m12 3.5 9 4.8-9 4.8-9-4.8 9-4.8Z"/><path d="m3.5 12.5 8.5 4.5 8.5-4.5M3.5 16.5 12 21l8.5-4.5"/>',
    "book" => '<path d="M4 5.5A1.5 1.5 0 0 1 5.5 4H11v15.5H5.5A1.5 1.5 0 0 1 4 18V5.5ZM20 5.5A1.5 1.5 0 0 0 18.5 4H13v15.5h5.5A1.5 1.5 0 0 0 20 18V5.5Z"/>',
    "globe" => '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c2.6 2.4 4 5.6 4 9s-1.4 6.6-4 9c-2.6-2.4-4-5.6-4-9s1.4-6.6 4-9Z"/>',
    "heart" => '<path d="M12 20s-7.5-4.6-7.5-9.7A4.3 4.3 0 0 1 12 7.4a4.3 4.3 0 0 1 7.5 2.9C19.5 15.4 12 20 12 20Z"/>',
    "terminal" => '<path d="m5 7 5 5-5 5M12.5 17H19"/>',
    "box" => '<path d="M12 3.5 20 7.5v9l-8 4-8-4v-9l8-4Z"/><path d="M4 7.5 12 11.5l8-4M12 11.5V20.5"/>',
    "more" => '<path d="M5.5 12h.01M12 12h.01M18.5 12h.01"/>',
    "git-pr" => '<circle cx="6" cy="5" r="2"/><circle cx="6" cy="19" r="2"/><circle cx="18" cy="19" r="2"/><path d="M6 7v10M18 17V9a2 2 0 0 0-2-2h-4M10 4.5 12.5 7 10 9.5"/>',
    "shield" => '<path d="M12 3.5 19 6v6c0 4.4-3 7.4-7 8.8-4-1.4-7-4.4-7-8.8V6l7-2.5Z"/><path d="m9 12 2.2 2.2L15 10.4"/>',
    "zap" => '<path d="M13 3 5 13.5h6L10.5 21 19 10.5h-6L13 3Z"/>',
    "user" => '<circle cx="12" cy="8" r="4"/><path d="M4.5 20.5c1-4 4-6 7.5-6s6.5 2 7.5 6"/>',
    "link" => '<path d="M10 14a4 4 0 0 0 5.7 0l3-3A4 4 0 0 0 13 5.3l-1.2 1.2M14 10a4 4 0 0 0-5.7 0l-3 3A4 4 0 0 0 11 18.7l1.2-1.2"/>',
    "list-checks" => '<path d="m4 6.5 1.6 1.6L8.5 5M4 12.5l1.6 1.6 2.9-3.1M4 18.5l1.6 1.6 2.9-3.1M12 7h8M12 13h8M12 19h8"/>',
    "file-text" => '<path d="M6.5 3.5h7L18 8v11.5a1 1 0 0 1-1 1H6.5a1 1 0 0 1-1-1v-15a1 1 0 0 1 1-1Z"/><path d="M13.5 3.5V8H18M8.5 12.5h7M8.5 16h5"/>',
    "send" => '<path d="M20.5 3.5 3.5 10.8l6.8 2.9 2.9 6.8 7.3-17Z"/><path d="m10.3 13.7 4.4-4.4"/>',
    "eye" => '<path d="M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12Z"/><circle cx="12" cy="12" r="2.8"/>',
    "cpu" => '<rect x="6" y="6" width="12" height="12" rx="2"/><rect x="9.5" y="9.5" width="5" height="5" rx="1"/><path d="M9.5 2.5V6M14.5 2.5V6M9.5 18v3.5M14.5 18v3.5M2.5 9.5H6M2.5 14.5H6M18 9.5h3.5M18 14.5h3.5"/>',
    "flask" => '<path d="M9.5 3.5h5M10 3.5v6L4.8 18.8A1.5 1.5 0 0 0 6.1 21h11.8a1.5 1.5 0 0 0 1.3-2.2L14 9.5v-6"/><path d="M7.5 15h9"/>',
    "dot" => '<circle cx="12" cy="12" r="4"/>',
    "book-open" => '<path d="M3.5 5.5h6a2.5 2.5 0 0 1 2.5 2.5v11.5a2 2 0 0 0-2-2H3.5V5.5ZM20.5 5.5h-6A2.5 2.5 0 0 0 12 8v11.5a2 2 0 0 1 2-2h6.5V5.5Z"/>',
    "board" => '<rect x="3.5" y="4.5" width="17" height="15" rx="2"/><path d="M8.5 4.5v15M15.5 4.5v15"/><path d="M5.5 8.5h.8M11 8.5h2.4M17.5 8.5h1"/>',
    "download" => '<path d="M12 4v10.5M8 11l4 4 4-4M4.5 19.5h15"/>',
    "upload" => '<path d="M12 15.5V5M8 8.5l4-4 4 4M4.5 19.5h15"/>',
    "grip" => '<circle cx="9" cy="6.5" r="1.15"/><circle cx="15" cy="6.5" r="1.15"/><circle cx="9" cy="12" r="1.15"/><circle cx="15" cy="12" r="1.15"/><circle cx="9" cy="17.5" r="1.15"/><circle cx="15" cy="17.5" r="1.15"/>'
  }.freeze

  HEAVY_STROKE = %w[more].freeze

  def icon(name, size: 20, css: nil, stroke: 1.75)
    key = name.to_s
    inner = ICONS[key] || ICONS["box"]
    width = HEAVY_STROKE.include?(key) ? [ stroke.to_f + 1.1, 2.8 ].max : stroke
    tag.svg(
      inner.html_safe, xmlns: "http://www.w3.org/2000/svg", viewBox: "0 0 24 24", width: size, height: size,
      fill: "none", stroke: "currentColor", "stroke-width": width, "stroke-linecap": "round",
      "stroke-linejoin": "round", class: [ "icon", "icon-#{key}", css ].compact.join(" "), "aria-hidden": "true",
      focusable: "false"
    )
  end
end
