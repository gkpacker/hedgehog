defmodule Naive.TuningTest do
  use ExUnit.Case, async: true

  alias Core.Candles
  alias Naive.{Backtest, Tuning}
  alias Naive.Backtest.Result

  @budget Decimal.new(100)
  @fee Decimal.new("0.00075")
  @filters %{
    tick_size: Decimal.new("0.01"),
    step_size: Decimal.new("0.001"),
    min_notional: Decimal.new(10)
  }

  defp candles(prices) do
    for price <- prices do
      price = Candles.from_decimal(Decimal.new(price))
      {price, price, price, price}
    end
  end

  test "run/5 sorts the settings by the first period and shows what they did in the later one" do
    # Small profits win in the first period and big ones in the later period.
    first = candles([100, 97, 100, 97, 100, 97, 100])
    later = candles([100, 97, 200])

    tries = Tuning.run(first, later, @budget, @filters, @fee)

    for try <- tries do
      assert try.settings.budget == @budget
      assert try.first == Backtest.run(first, try.settings, @filters, @fee)
      assert try.later == Backtest.run(later, try.settings, @filters, @fee)
    end

    totals = Enum.map(tries, &Result.total(&1.first))
    assert totals == Enum.sort(totals, {:desc, Decimal})

    best_later = Enum.max_by(tries, &Result.total(&1.later), Decimal)
    assert Decimal.lt?(hd(tries).settings.profit_interval, best_later.settings.profit_interval)
  end
end
