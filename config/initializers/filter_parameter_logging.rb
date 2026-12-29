# Esconde parâmetros sensíveis nos logs do Rails (além dos padrões do Rails).
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc,
  :api_key, :authorization, :bearer, :access_token, :refresh_token, :client_secret
]
