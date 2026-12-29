defmodule Naive.TraderTest do
  use Naive.TradingCase

  alias Naive.Trader

  @timeout {:error, {:http_error, :timeout}}

  # The exchange does what was asked, but its answer is lost.
  defp lose_answer(function) do
    test = self()

    stub(ExchangeMock, function, fn symbol, quantity, price, id ->
      {:ok, _order} = apply(BinanceMock, function, [symbol, quantity, price, id])
      send(test, {:placed, id})
      @timeout
    end)
  end

  defp refuse(function) do
    test = self()

    stub(ExchangeMock, function, fn _symbol, _quantity, _price, id ->
      send(test, {:refused, id})
      {:error, {:binance_error, %{code: -2010}}}
    end)
  end

  defp accept(function),
    do: stub(ExchangeMock, function, &apply(BinanceMock, function, [&1, &2, &3, &4]))

  # The request takes so long to fail that the next check becomes due before its end.
  defp fail_slowly(function) do
    test = self()

    stub(ExchangeMock, function, fn _symbol, _quantity, _price, id ->
      send(self(), :check)
      send(test, {:sent, id})
      @timeout
    end)

    stub(ExchangeMock, :get_order, fn symbol, id ->
      send(test, {:asked, id})
      BinanceMock.get_order(symbol, id)
    end)
  end

  defp assert_waits_to_ask(symbol, trader, timer_before) do
    assert_receive {:sent, id}
    settle(symbol)

    refute_received {:asked, ^id}
    refute Process.read_timer(timer_before)
    assert next_check(trader) > 20_000
  end

  test "sells at once when the purchase is filled as soon as it is placed", %{symbol: symbol} do
    stub(ExchangeMock, :order_limit_buy, fn symbol, quantity, price, id ->
      {:ok, order} = BinanceMock.order_limit_buy(symbol, quantity, price, id)
      {:ok, %{order | status: "FILLED"}}
    end)

    start(symbol)
    trade(symbol, "100")

    assert_order("BUY", "FILLED", "99.00", "10.000")
    assert_order("SELL", "NEW", "101.19", "10.000")
  end

  test "notices an order that was filled without an announcement, as in Binance",
       %{symbol: symbol} do
    start(symbol)
    trade(symbol, "100")
    assert_order("BUY", "NEW", "99.00", "10.000")

    stub(ExchangeMock, :get_order, fn symbol, id ->
      {:ok, order} = BinanceMock.get_order(symbol, id)
      {:ok, %{order | status: "FILLED"}}
    end)

    check(symbol)
    assert_order("SELL", "NEW", "101.19", "10.000")
    check(symbol)
    assert_order("SELL", "FILLED", "101.19", "10.000")
  end

  test "asks nothing before it has an order", %{symbol: symbol} do
    test = self()

    stub(ExchangeMock, :get_order, fn _symbol, id ->
      send(test, {:asked, id})
      {:error, :not_found}
    end)

    start(symbol)
    check(symbol)
    settle(symbol)
    refute_received {:asked, _id}
  end

  test "waits for the whole order to be filled", %{symbol: symbol} do
    start(symbol)
    trade(symbol, "100")
    assert_order("BUY", "NEW", "99.00", "10.000")

    stub(ExchangeMock, :get_order, fn symbol, id ->
      {:ok, order} = BinanceMock.get_order(symbol, id)
      {:ok, %{order | status: "PARTIALLY_FILLED"}}
    end)

    check(symbol)
    assert_order("BUY", "PARTIALLY_FILLED", "99.00", "10.000")
    settle(symbol)
    refute_received %Order{side: "SELL"}
  end

  describe "when the exchange refuses the purchase" do
    test "tries again after a while, and not at every price", %{symbol: symbol} do
      refuse(:order_limit_buy)
      trader = start(symbol)

      trade(symbol, "100")
      trade(symbol, "100")
      settle(symbol)
      assert_received {:refused, _id}
      refute_received {:refused, _id}

      accept(:order_limit_buy)
      check(symbol)
      new_trader(symbol, [trader])
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "10.000")
    end

    test "tries again with the settings of that moment", %{symbol: symbol} do
      refuse(:order_limit_buy)
      trader = start(symbol)
      trade(symbol, "100")
      assert_receive {:refused, _id}

      change_settings(symbol, budget: Decimal.new(200))
      Naive.start_trading(symbol)
      accept(:order_limit_buy)

      check(symbol)
      new_trader(symbol, [trader])
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "1.000")
    end

    test "finishes a shutdown", %{symbol: symbol} do
      refuse(:order_limit_buy)
      start(symbol)
      trade(symbol, "100")
      assert_receive {:refused, _id}
      Naive.shutdown_trading(symbol)

      assert_stops(symbol, fn -> check(symbol) end)
      assert status(symbol) == :off
    end
  end

  describe "when the answer of the exchange is lost" do
    test "goes on with the purchase that exists, and does not buy again", %{symbol: symbol} do
      lose_answer(:order_limit_buy)
      start(symbol)

      trade(symbol, "100")
      assert_receive {:placed, id}
      trade(symbol, "100")
      check(symbol)

      assert %Order{client_order_id: ^id} = assert_order("BUY", "NEW", "99.00", "10.000")
      trade(symbol, "98.99")
      assert_order("SELL", "NEW", "101.19", "10.000")
      refute_received {:placed, _id}
    end

    test "gives the exchange time to accept the purchase before it asks", %{symbol: symbol} do
      fail_slowly(:order_limit_buy)
      trader = start(symbol)
      timer = :sys.get_state(trader).check_timer

      trade(symbol, "100")
      assert_waits_to_ask(symbol, trader, timer)
    end

    test "gives the exchange time to accept the sale before it asks", %{symbol: symbol} do
      fail_slowly(:order_limit_sell)
      trader = start(symbol)
      timer = :sys.get_state(trader).check_timer
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "10.000")

      trade(symbol, "98.99")
      assert_waits_to_ask(symbol, trader, timer)
    end

    test "goes on with the sale that exists, and does not sell again", %{symbol: symbol} do
      lose_answer(:order_limit_sell)
      start(symbol)
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "10.000")

      trade(symbol, "98.99")
      assert_receive {:placed, id}
      check(symbol)

      assert %Order{client_order_id: ^id} = assert_order("SELL", "NEW", "101.19", "10.000")
      settle(symbol)
      refute_received {:placed, _id}
    end
  end

  test "sells later when the exchange refuses the sale", %{symbol: symbol} do
    refuse(:order_limit_sell)
    start(symbol)
    trade(symbol, "100")
    assert_order("BUY", "NEW", "99.00", "10.000")
    trade(symbol, "98.99")
    assert_receive {:refused, _id}

    accept(:order_limit_sell)
    check(symbol)
    assert_order("SELL", "NEW", "101.19", "10.000")
  end

  test "asks again later when the exchange does not answer about an order", %{symbol: symbol} do
    trader = start(symbol)
    trade(symbol, "100")
    assert_order("BUY", "NEW", "99.00", "10.000")

    stub(ExchangeMock, :get_order, fn _symbol, _id -> @timeout end)
    trade(symbol, "98.99")
    check(symbol)
    settle(symbol)
    assert traders(symbol) == [trader]

    stub(ExchangeMock, :get_order, &BinanceMock.get_order/2)
    check(symbol)
    assert_order("SELL", "NEW", "101.19", "10.000")
  end

  test "keeps waiting for an order that the exchange lost", %{symbol: symbol} do
    trader = start(symbol)
    trade(symbol, "100")
    assert_order("BUY", "NEW", "99.00", "10.000")

    stub(ExchangeMock, :get_order, fn _symbol, _id -> {:error, :not_found} end)
    check(symbol)
    settle(symbol)

    assert traders(symbol) == [trader]
  end

  test "finishes when it starts again after its sale was filled", %{symbol: symbol} do
    order = %Order{
      order_id: 1,
      client_order_id: "finished-buy",
      symbol: symbol,
      side: "BUY",
      status: "FILLED",
      price: Decimal.new(99),
      original_quantity: Decimal.new(10)
    }

    sale = %{order | client_order_id: "finished-sell", side: "SELL"}
    stub(ExchangeMock, :get_order, fn ^symbol, "finished-sell" -> {:ok, sale} end)

    trader =
      start_supervised!(
        {Trader,
         %Trader.State{
           id: "finished",
           symbol: symbol,
           budget: Decimal.new(1000),
           buy_down_interval: Decimal.new("0.01"),
           profit_interval: Decimal.new("0.02"),
           rebuy_interval: Decimal.new("0.05"),
           tick_size: filters().tick_size,
           step_size: filters().step_size,
           buy_order: order,
           sell_order: sale
         }}
      )

    ref = Process.monitor(trader)
    send(trader, :check)
    assert_receive {:DOWN, ^ref, :process, ^trader, :normal}
  end
end
