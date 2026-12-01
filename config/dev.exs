import Config

# For development, we disable any cache and enable
# debugging and code reloading.
#
# The watchers configuration can be used to run external
# watchers to your application. For example, we can use it
# to bundle .js and .css sources.
config :riichi_advanced, RiichiAdvancedWeb.Endpoint,
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  watchers: [
    esbuild: {Esbuild, :install_and_run, [:riichi_advanced, ~w(--sourcemap=inline --watch)]},
  ]

# Watch static and templates for browser reloading.
config :riichi_advanced, RiichiAdvancedWeb.Endpoint,
  live_reload: [
    patterns: [
      ~r"priv/static/(?!uploads/).*(\.js|\.css|\.png|\.jpeg|\.jpg|\.gif|\.svg)$",
      ~r"priv/gettext/.*(po)$",
      ~r"lib/riichi_advanced_web/(controllers|live|components)/.*(ex|heex)$",
      ~r"priv/svgs/.*(svg)$"
    ]
  ]

# Enable dev routes for dashboard and mailbox
config :riichi_advanced, dev_routes: true

# Do not include metadata nor timestamps in development logs
config :logger, :console, format: "[$level] $message\n"

# Set a higher stacktrace during development. Avoid configuring such
# in production as building large stacktraces may be expensive.
config :phoenix, :stacktrace_depth, 20

# Initialize plugs at runtime for faster development compilation
config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  # Include HEEx debug annotations as HTML comments in rendered markup
  debug_heex_annotations: true,
  # Enable helpful, but potentially expensive runtime checks
  enable_expensive_runtime_checks: true

config :logger, level: :info
