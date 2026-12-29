# This file configures all the applications of the umbrella and their dependencies.
import Config

config :logger, level: :info

postgres = [
  username: "postgres",
  password: "postgres",
  hostname: System.get_env("PGHOST", "localhost"),
  port: String.to_integer(System.get_env("PGPORT", "5432"))
]

config :streamer, Streamer.Repo, [database: "streamer"] ++ postgres
config :naive, Naive.Repo, [database: "naive"] ++ postgres
config :data_warehouse, DataWarehouse.Repo, [database: "data_warehouse"] ++ postgres

config :streamer, ecto_repos: [Streamer.Repo]
config :naive, ecto_repos: [Naive.Repo]
config :data_warehouse, ecto_repos: [DataWarehouse.Repo]

# The prices and the orders must be from the same exchange. These addresses only have the
# public prices of Binance, which are enough for the simulated orders. Real orders need
# https://api.binance.com, or wss://stream.binance.us:9443/ws and https://api.binance.us for
# an account of Binance US. The API keys are in runtime.exs.
config :streamer, stream_endpoint: "wss://data-stream.binance.vision/ws"
config :binance, end_point: "https://data-api.binance.vision"

# The prices of the past, for mix naive.backtest.
config :core, candles_endpoint: "https://data.binance.vision"

config :naive,
  # BinanceMock simulates the orders. Core.Exchange.Binance places real ones.
  exchange: BinanceMock,
  trading: %{
    defaults: %{
      chunks: 2,
      # In the currency of the prices: 200 dollars in BTCUSDT and 200 reais in BTCBRL.
      budget: 200,
      buy_down_interval: 0.0005,
      profit_interval: 0.0012,
      rebuy_interval: 0.005
    }
  }

if config_env() == :test, do: import_config("test.exs")
