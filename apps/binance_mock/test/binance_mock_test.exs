defmodule BinanceMockTest do
  use ExUnit.Case, async: false

  alias Core.Exchange.Order
  alias Core.{FakeBinance, PubSub, TradeEvent}

  @quantity Decimal.new("0.5")

  setup do
    symbol = "MOCK#{System.unique_integer([:positive])}"
    PubSub.subscribe(PubSub.topic(:filled_orders, symbol))

    %{symbol: symbol}
  end

  defp trade(symbol, price) do
    PubSub.broadcast(%TradeEvent{symbol: symbol, price: Decimal.new(price)})
  end

  test "accepts an order and leaves it open", %{symbol: symbol} do
    price = Decimal.new(100)

    assert {:ok, %Order{} = order} =
             BinanceMock.order_limit_buy(symbol, @quantity, price, "a-buy")

    assert %{
             client_order_id: "a-buy",
             symbol: ^symbol,
             side: "BUY",
             type: "LIMIT",
             time_in_force: "GTC",
             status: "NEW",
             price: ^price,
             original_quantity: @quantity
           } = order

    assert Decimal.equal?(order.executed_quantity, 0)
    assert BinanceMock.get_order(symbol, "a-buy") == {:ok, order}
  end

  test "does not repeat an order id, even after a restart", %{symbol: symbol} do
    {:ok, first} = BinanceMock.order_limit_buy(symbol, @quantity, Decimal.new(100), "a-buy")
    {:ok, second} = BinanceMock.order_limit_sell(symbol, @quantity, Decimal.new(200), "a-sell")

    :ok = Supervisor.terminate_child(BinanceMock.Supervisor, BinanceMock)
    {:ok, _pid} = Supervisor.restart_child(BinanceMock.Supervisor, BinanceMock)
    {:ok, third} = BinanceMock.order_limit_buy(symbol, @quantity, Decimal.new(100), "b-buy")

    assert first.order_id < second.order_id
    assert second.order_id < third.order_id
  end

  test "fills and announces an order when the market goes past its price", %{symbol: symbol} do
    {:ok, _order} = BinanceMock.order_limit_buy(symbol, @quantity, Decimal.new(100), "a-buy")
    {:ok, _order} = BinanceMock.order_limit_sell(symbol, @quantity, Decimal.new(200), "a-sell")

    trade(symbol, "99")
    assert_receive {:order_filled, "a-buy"}
    assert {:ok, %Order{status: "FILLED"}} = BinanceMock.get_order(symbol, "a-buy")
    assert {:ok, %Order{status: "NEW"}} = BinanceMock.get_order(symbol, "a-sell")

    trade(symbol, "201")
    assert_receive {:order_filled, "a-sell"}
    assert {:ok, %Order{status: "FILLED"}} = BinanceMock.get_order(symbol, "a-sell")
    assert {:ok, %Order{status: "FILLED"}} = BinanceMock.get_order(symbol, "a-buy")
  end

  test "does not mix the orders of two symbols", %{symbol: symbol} do
    {:ok, order} = BinanceMock.order_limit_buy(symbol, @quantity, Decimal.new(100), "a-buy")
    other = symbol <> "B"
    {:ok, _order} = BinanceMock.order_limit_buy(other, @quantity, Decimal.new(100), "b-buy")
    PubSub.subscribe(PubSub.topic(:filled_orders, other))

    trade(other, "99")

    assert_receive {:order_filled, "b-buy"}
    assert BinanceMock.get_order(symbol, "a-buy") == {:ok, order}
    assert BinanceMock.get_order(symbol, "b-buy") == {:error, :not_found}
  end

  test "does not know an order that was never placed", %{symbol: symbol} do
    assert BinanceMock.get_order(symbol, "a-buy") == {:error, :not_found}
  end

  test "has the symbols and the rules of Binance" do
    FakeBinance.answer_with(~s({
      "timezone": "UTC", "serverTime": 0, "rateLimits": [], "exchangeFilters": [],
      "symbols": [{"symbol": "BTCUSDT", "filters": [
        {"filterType": "PRICE_FILTER", "tickSize": "0.01"},
        {"filterType": "LOT_SIZE", "stepSize": "0.001"},
        {"filterType": "NOTIONAL", "minNotional": "10"}
      ]}]
    }))

    assert BinanceMock.fetch_symbols() == {:ok, ["BTCUSDT"]}

    assert {:ok, %{tick_size: tick_size}} = BinanceMock.fetch_symbol_filters("BTCUSDT")
    assert tick_size == Decimal.new("0.01")
  end
end
