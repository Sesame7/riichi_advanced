import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.

if config_env() in [:dev, :prod] do
  http_port = String.to_integer(System.get_env("HTTP_PORT", "4001"))

  secret_key_base =
    if config_env() == :prod do
      System.fetch_env!("SECRET_KEY")
    else
      System.get_env("SECRET_KEY") || Base.encode64(:crypto.strong_rand_bytes(48))
    end

  config :riichi_advanced, RiichiAdvancedWeb.Endpoint,
    http: [ip: {0, 0, 0, 0}, port: http_port],
    secret_key_base: secret_key_base,
    session_cookie_key: System.get_env("SESSION_COOKIE_KEY")
end
