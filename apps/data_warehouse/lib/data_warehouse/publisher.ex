defmodule DataWarehouse.Publisher do
  @moduledoc """
  Replays the stored trades as if they happened now, to test a strategy with the prices
  of the past. The dates are in UTC and `to` is not included. `interval` is the pause
  between two trades, in milliseconds.

      DataWarehouse.Publisher.start_link(%{
        type: :trade_events,
        symbol: "BTCUSDT",
        from: "2026-12-01",
        to: "2026-12-02",
        interval: 5
      })

  Stop storing the `"trade_events"` of the symbol first, or they are stored again.
  """

  use Task

  alias Core.PubSub
  alias DataWarehouse.{Repo, TradeEvents}

  require Logger

  @progress_step 10_000

  def start_link(%{} = options), do: Task.start_link(__MODULE__, :run, [options])

  def run(%{type: :trade_events, symbol: symbol, from: from, to: to, interval: interval}) do
    symbol = String.upcase(symbol)
    from = Date.from_iso8601!(from)
    to = Date.from_iso8601!(to)

    Logger.info("Replaying the trades of #{symbol} from #{from} to #{to}")

    {:ok, count} =
      Repo.transact(
        fn -> {:ok, symbol |> TradeEvents.stream(from, to) |> publish(interval)} end,
        timeout: :infinity
      )

    Logger.info("Replayed #{count} trades of #{symbol}")
  end

  defp publish(events, interval) do
    Enum.reduce(events, 0, fn event, count ->
      Process.sleep(interval)
      PubSub.broadcast(event)

      count = count + 1
      if rem(count, @progress_step) == 0, do: Logger.info("Replayed #{count} trades so far")

      count
    end)
  end
end
