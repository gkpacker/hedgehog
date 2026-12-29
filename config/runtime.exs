import Config

# Only needed to place real orders.
config :binance,
  api_key: System.get_env("BINANCE_API_KEY", ""),
  secret_key: System.get_env("BINANCE_SECRET_KEY", "")
