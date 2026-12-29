# Cabeçalhos de segurança adicionais (além dos padrões do Rails: X-Frame-Options,
# X-Content-Type-Options, Referrer-Policy, X-Permitted-Cross-Domain-Policies).
# A aplicação não usa câmera, microfone, geolocalização, pagamento ou USB.
Rails.application.config.action_dispatch.default_headers =
  Rails.application.config.action_dispatch.default_headers.merge(
    "Permissions-Policy" => "camera=(), microphone=(), geolocation=(), payment=(), usb=()"
  )
