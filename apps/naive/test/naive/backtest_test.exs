defmodule Naive.BacktestTest do
  # The settings and the filters are the ones that Naive.TradingCase explains.
  use Naive.TradingCase

  alias Core.Candles
  alias Naive.Backtest
  alias Naive.Backtest.Result

  @fee Decimal.new("0.001")

  defp candles(candles) do
    for candle <- candles do
      candle
      |> Tuple.to_list()
      |> Enum.map(&(&1 |> to_string() |> Decimal.new() |> Candles.from_decimal()))
      |> List.to_tuple()
    end
  end

  defp run(candles, settings \\ settings(), filters \\ filters()) do
    candles |> candles() |> Backtest.run(settings, filters, @fee)
  end

  defp assert_amount(amount, expected), do: assert(Decimal.equal?(amount, expected))

  describe "run/4" do
    test "buys below the open price and sells with the profit, after the fees" do
      result = run([{100, 100, 98.99, 99}, {99, 101.2, 99, 101}])

      assert result.trades == 1
      # 10 * (101.19 * 0.999 - 99 * 1.001)
      assert_amount(result.earned, "19.8981")
      assert_amount(result.unsold, 0)
      # At the lowest price: 10 * (98.99 * 0.999 - 99 * 1.001)
      assert_amount(result.worst, "-2.0799")
      assert_amount(Result.total(result), "19.8981")
    end

    test "fills an order only when the price goes past it" do
      assert run([{100, 100, 99, 99}, {99, 102, 99, 102}]) == %Result{}

      bought = [{100, 100, 99, 99}, {99, 99, "98.99999999", 99}]
      # 10 * (99 * 0.999 - 99 * 1.001)
      assert_amount(run(bought).unsold, "-1.98")

      assert run(bought ++ [{99, "101.19", 94, 94}]).trades == 0
      assert run(bought ++ [{99, "101.19000001", 99, 101}]).trades == 1
    end

    test "remembers the worst moment, also when nothing is bought or sold in it" do
      result = run([{100, 100, 98.99, 99}, {99, 99, 95, 98}])

      # 10 * (95 * 0.999 - 99 * 1.001) and 10 * (98 * 0.999 - 99 * 1.001)
      assert_amount(result.worst, "-41.94")
      assert_amount(result.unsold, "-11.97")
    end

    test "does not sell in the minute of the purchase" do
      result = run([{100, 102, 98, 102}])

      assert result.trades == 0
      # 10 * (102 * 0.999 - 99 * 1.001)
      assert_amount(result.unsold, "27.99")
    end

    test "buys again at the price that comes after a sale" do
      result = run([{100, 100, 98, 98}, {98, 102, 98, 102}, {110, 110, 108, 108}])

      assert result.trades == 1
      # 1000 / 110 = 9.090 at 108.90: 9.090 * (108 * 0.999 - 108.90 * 1.001)
      assert_amount(result.unsold, "-10.152621")
    end

    test "each purchase adds one more when the price falls, up to the chunks" do
      falls = [
        {100, 100, 94.04, 94.04},
        {94.04, 94.04, 93, 93},
        {93, 93, 80, 80},
        {80, 80, 70, 70}
      ]

      # 10 * (70 * 0.999 - 99 * 1.001) + 10.633 * (70 * 0.999 - 93.09 * 1.001)
      assert_amount(run(falls).unsold, "-538.94010597")
      # At 94.05 it does not ask yet: 10 * (90 * 0.999 - 99 * 1.001)
      at_the_limit = [{100, 100, 94.05, 94.05}, {94.05, 94.05, 90, 90}]
      assert_amount(run(at_the_limit).unsold, "-91.89")

      # With one chunk: 20 * (70 * 0.999 - 99 * 1.001)
      assert_amount(run(falls, %{settings() | chunks: 1}).unsold, "-583.38")
    end

    test "does not buy less than the minimum of the exchange" do
      falls = [{100, 100, 90, 90}]

      # Each purchase is 10.000 at 99.00.
      at_the_minimum = run(falls, settings(), %{filters() | min_notional: Decimal.new(990)})
      assert Decimal.negative?(at_the_minimum.unsold)

      assert run(falls, settings(), %{filters() | min_notional: Decimal.new("990.01")}) ==
               %Result{}
    end

    test "earns the same as the bot with the same prices", %{symbol: symbol} do
      change_settings(symbol, chunks: 3)
      start(symbol)

      prices = random_prices(500)
      by_the_bot = trade_with_the_bot(symbol, prices)
      simulated = run(Enum.map(prices, &{&1, &1, &1, &1}), %{settings() | chunks: 3})

      assert by_the_bot.trades > 20
      assert Decimal.negative?(by_the_bot.unsold)
      assert simulated.trades == by_the_bot.trades
      assert_amount(simulated.earned, by_the_bot.earned)
      assert_amount(simulated.unsold, by_the_bot.unsold)
      assert_amount(simulated.worst, by_the_bot.worst)
    end
  end

  test "hold/3 buys with the whole budget at the first price and sells at the last one" do
    candles = candles([{100, 150, 90, 120}, {120, 210, 120, 200}])

    # With a fee of 25% it buys 1000 / 125 = 8, and gets 150 for each.
    assert_amount(Backtest.hold(candles, Decimal.new(1000), Decimal.new("0.25")), 200)
  end

  # They are the same in every run. Each one is up to 2% above or below the one before, and
  # tends to go back to 100, so that there are many trades.
  defp random_prices(count) do
    :rand.seed(:exsss, {3, 2, 3})

    100.0
    |> Stream.iterate(fn price ->
      Float.round(price * (0.98 + 0.04 * :rand.uniform()) + 0.02 * (100 - price), 2)
    end)
    |> Enum.take(count)
  end

  # The result of the orders that the bot really placed.
  defp trade_with_the_bot(symbol, prices) do
    {result, _bought} =
      Enum.reduce(prices, {%Result{}, %{}}, fn price, {result, bought} ->
        trade(symbol, to_string(price))
        settle(symbol)
        {result, bought} = add_filled_orders(result, bought)

        unsold =
          Enum.reduce(bought, 0, fn {_id, buy}, sum -> Decimal.add(sum, profit(buy, price)) end)

        worst = Decimal.min(result.worst, Decimal.add(result.earned, unsold))

        {%{result | unsold: unsold, worst: worst}, bought}
      end)

    result
  end

  defp add_filled_orders(result, bought) do
    receive do
      %Order{status: "FILLED", side: "BUY"} = buy ->
        add_filled_orders(result, Map.put(bought, trade_id(buy), buy))

      %Order{status: "FILLED", side: "SELL"} = sell ->
        {buy, bought} = Map.pop!(bought, trade_id(sell))
        earned = Decimal.add(result.earned, profit(buy, sell.price))

        add_filled_orders(%{result | trades: result.trades + 1, earned: earned}, bought)
    after
      0 -> {result, bought}
    end
  end

  defp trade_id(order), do: order.client_order_id |> String.split("-") |> hd()

  defp profit(buy, price) do
    price = price |> to_string() |> Decimal.new()
    received = Decimal.sub(price, Decimal.mult(price, @fee))
    paid = Decimal.add(buy.price, Decimal.mult(buy.price, @fee))

    Decimal.mult(buy.original_quantity, Decimal.sub(received, paid))
  end
end
