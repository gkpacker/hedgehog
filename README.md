# Hedgehog

A trading bot for Binance. For each symbol, it buys a little below the market price, sells
with a small profit and starts again. By default it simulates the orders on the real
prices, so it uses no money.

It is an Elixir umbrella. The apps send each other messages through `Core.PubSub`:

| App              | What it does                                                               |
| ---------------- | -------------------------------------------------------------------------- |
| `streamer`       | Receives the trades of the market from Binance.                            |
| `naive`          | Trades. `Naive.Strategy` calculates the prices.                            |
| `binance_mock`   | Simulates the orders.                                                      |
| `data_warehouse` | Stores the trades and the orders, estimates the profit and replays trades. |
| `core`           | Has what the others share, such as the messages and the Binance client.    |

## Setup

You need Docker, and [mise](https://mise.jdx.dev) or the versions of Erlang and Elixir in
`.tool-versions`.

```sh
mise install
docker compose up -d
mix deps.get
mix ecto.create
mix ecto.migrate
# Add all the symbols of the exchange, turned off.
mix run apps/streamer/priv/seed_settings.exs
mix run apps/naive/priv/seed_settings.exs
```

If something else uses port 5432, set `PGPORT` to another port for all the commands.

## Use

Run `iex -S mix`:

```elixir
DataWarehouse.start_storing("trade_events", "BTCUSDT")
DataWarehouse.start_storing("orders", "BTCUSDT")
Naive.start_trading("BTCUSDT")
Streamer.start_streaming("BTCUSDT")

# What the purchases of the last hour earned, after the fees. `unsold` is what selling the
# ones that are still open at the last price would add. It is usually a loss.
DataWarehouse.estimate_profits_since_minutes_ago("BTCUSDT", 60)
# => %{trades: 3, earned: Decimal.new("0.24"), unsold: Decimal.new("-1.12")}

# Finishes the trades that are open and then stops.
Naive.shutdown_trading("BTCUSDT")
```

What is on starts again with the application.

## Choose the settings

Each symbol has its own settings, which `Naive.Schema.Settings` explains. They start with the
defaults in `config/config.exs`, and this changes them from the next purchase on:

```elixir
Naive.update_settings("BTCBRL", budget: 100, chunks: 3, profit_interval: "0.02")
```

First try them with the prices of the past, which needs no database and no account:

```sh
# The default settings, and then others.
mix naive.backtest BTCBRL 2026-01 2026-11
mix naive.backtest BTCBRL 2026-01 2026-11 --chunks 3 --profit-interval 0.02

# Hundreds of settings, chosen in the first months and checked in the last ones.
mix naive.backtest BTCBRL 2026-01 2026-11 --tune
```

Do not expect a profit from this strategy. It earns little when the price rises, and it never
sells with a loss, so it keeps almost all of a fall. It also never moves a purchase that the
price left behind, so it can stop trading for months. In 30 periods of 4 months of BTCBRL and
ETHBRL, from December 2021 to November 2026, the default settings lost 13% on average, the
ones that `--tune` chose in the 8 months before lost 1.5%, and buying once and waiting earned
4%.

`DataWarehouse.Publisher` replays the trades that were stored, to see the whole bot at work
with them.

## Tests

`mix test` needs the database of the setup. It uses separate databases and never calls
Binance.

## Real orders

They were never tested with a real account. They need, in `config/config.exs`:

```elixir
config :binance, end_point: "https://api.binance.com"
config :naive, exchange: Core.Exchange.Binance
```

They also need the environment variables `BINANCE_API_KEY` and `BINANCE_SECRET_KEY`, of a key
that can trade but cannot withdraw. Before that, know that the bot:

- forgets its open orders when it restarts, and they stay open in the exchange;
- sells all that it bought, so the account must pay the fees in BNB, or there is not enough
  to sell;
- does not check the minimum value of an order, such as 10 reais in BTCBRL, and the budget is
  split between the chunks;
- waits forever for an order that somebody cancelled;
- asks about each open order every 5 seconds, which can exceed the limits of Binance with
  many symbols.
