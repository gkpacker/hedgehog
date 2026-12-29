import Config

config :logger, level: :warning

config :streamer, Streamer.Repo,
  database: "streamer_test",
  pool: Ecto.Adapters.SQL.Sandbox

config :naive, Naive.Repo,
  database: "naive_test",
  pool: Ecto.Adapters.SQL.Sandbox

config :data_warehouse, DataWarehouse.Repo,
  database: "data_warehouse_test",
  pool: Ecto.Adapters.SQL.Sandbox

# Nothing listens on these addresses, so a test that forgets its fake server fails
# instead of reaching Binance.
config :streamer, stream_endpoint: "ws://127.0.0.1:9/ws"
config :binance, end_point: "http://127.0.0.1:9"
config :core, candles_endpoint: "http://127.0.0.1:9"

config :naive, exchange: Naive.ExchangeMock
