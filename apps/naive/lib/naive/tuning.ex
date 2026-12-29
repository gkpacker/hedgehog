defmodule Naive.Tuning do
  @moduledoc """
  Tries many settings with the prices of the past.

  Among hundreds of settings, some always look good by luck. So it chooses them in one
  period and also shows what they did in a later one, which took no part in the choice.
  Only the later period says something about the future.
  """

  alias Core.Candles
  alias Naive.Backtest
  alias Naive.Backtest.Result
  alias Naive.Schema.Settings

  @chunks [1, 2, 3, 5]
  @buy_down_intervals ~w(0.0005 0.002 0.005 0.01 0.02)
  @profit_intervals ~w(0.0012 0.005 0.01 0.02 0.05 0.1 0.2)
  @rebuy_intervals ~w(0.005 0.01 0.02 0.05 0.1)

  @type try :: %{settings: Settings.t(), first: Result.t(), later: Result.t()}

  @doc "Returns all the tries with this budget, from the best to the worst of the first period."
  @spec run(
          first :: [Candles.candle(), ...],
          later :: [Candles.candle(), ...],
          budget :: Decimal.t(),
          Core.Exchange.filters(),
          fee :: Decimal.t()
        ) :: [try]
  def run(first, later, budget, filters, fee) do
    budget
    |> combinations()
    |> Enum.map(fn settings ->
      %{
        settings: settings,
        first: Backtest.run(first, settings, filters, fee),
        later: Backtest.run(later, settings, filters, fee)
      }
    end)
    |> Enum.sort_by(&Result.total(&1.first), {:desc, Decimal})
  end

  defp combinations(budget) do
    for chunks <- @chunks,
        buy_down_interval <- @buy_down_intervals,
        profit_interval <- @profit_intervals,
        rebuy_interval <- @rebuy_intervals,
        # With one chunk nobody buys again, so this interval does not matter.
        chunks > 1 or rebuy_interval == hd(@rebuy_intervals) do
      %Settings{
        chunks: chunks,
        budget: budget,
        buy_down_interval: Decimal.new(buy_down_interval),
        profit_interval: Decimal.new(profit_interval),
        rebuy_interval: Decimal.new(rebuy_interval)
      }
    end
  end
end
