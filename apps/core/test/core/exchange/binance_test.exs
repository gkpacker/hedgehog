defmodule Core.Exchange.BinanceTest do
  use ExUnit.Case, async: false

  alias Core.Exchange.{Binance, Order}
  alias Core.FakeBinance

  @placed_order ~s({
    "symbol": "BTCUSDT", "orderId": 28, "orderListId": -1,
    "clientOrderId": "trade1-sell", "transactTime": 1507725176595,
    "price": "0.10000000", "origQty": "0.00010000", "executedQty": "0.00000000",
    "cummulativeQuoteQty": "0.00000000", "status": "NEW", "timeInForce": "GTC",
    "type": "LIMIT", "side": "SELL", "fills": []
  })

  @queried_order ~s({
    "symbol": "BTCUSDT", "orderId": 28, "orderListId": -1,
    "clientOrderId": "trade1-buy", "price": "0.10000000",
    "origQty": "1.00000000", "executedQty": "1.00000000",
    "cummulativeQuoteQty": "0.09990000", "status": "FILLED", "timeInForce": "GTC",
    "type": "LIMIT", "side": "BUY", "stopPrice": "0.0", "icebergQty": "0.0",
    "time": 1499827319559, "updateTime": 1499827320000, "isWorking": true
  })

  @exchange_info ~s({
    "timezone": "UTC", "serverTime": 1565246363776, "rateLimits": [], "exchangeFilters": [],
    "symbols": [{"symbol": "BTCUSDT", "filters": [
      {"filterType": "PRICE_FILTER", "minPrice": "0.01", "maxPrice": "1000", "tickSize": "0.01000000"},
      {"filterType": "LOT_SIZE", "minQty": "0.1", "maxQty": "9000", "stepSize": "0.00001000"},
      {"filterType": "NOTIONAL", "minNotional": "5.00000000", "maxNotional": "9000000"}
    ]}]
  })

  describe "order_limit_buy/4 and order_limit_sell/4" do
    test "place a limit order that stays open until it is filled or cancelled" do
      FakeBinance.answer_with(@placed_order)

      quantity = Decimal.new("2.5")

      assert {:ok, _order} =
               Binance.order_limit_buy("BTCUSDT", quantity, Decimal.new("48475.75"), "trade1-buy")

      assert_received {:request, "POST", "/api/v3/order", params}

      assert %{
               "symbol" => "BTCUSDT",
               "side" => "BUY",
               "type" => "LIMIT",
               "timeInForce" => "GTC",
               "quantity" => "2.5",
               "price" => "48475.75",
               "newClientOrderId" => "trade1-buy"
             } = params

      assert {:ok, _order} =
               Binance.order_limit_sell("BTCUSDT", quantity, Decimal.new("48631"), "trade1-sell")

      assert_received {:request, "POST", "/api/v3/order",
                       %{"side" => "SELL", "newClientOrderId" => "trade1-sell"}}
    end

    test "write the numbers without an exponent, which Binance refuses" do
      FakeBinance.answer_with(@placed_order)

      Binance.order_limit_sell("BTTCUSDT", Decimal.new("1E+3"), Decimal.new("1.2E-7"), "id")

      assert_received {:request, "POST", _path, %{"quantity" => "1000", "price" => "0.00000012"}}
    end

    test "return the order that Binance created" do
      FakeBinance.answer_with(@placed_order)

      assert Binance.order_limit_sell("BTCUSDT", Decimal.new("0.0001"), Decimal.new("0.1"), "id") ==
               {:ok,
                %Order{
                  order_id: 28,
                  client_order_id: "trade1-sell",
                  symbol: "BTCUSDT",
                  side: "SELL",
                  type: "LIMIT",
                  time_in_force: "GTC",
                  status: "NEW",
                  price: Decimal.new("0.10000000"),
                  original_quantity: Decimal.new("0.00010000"),
                  executed_quantity: Decimal.new("0.00000000"),
                  cummulative_quote_quantity: nil,
                  time: 1_507_725_176_595,
                  update_time: 1_507_725_176_595
                }}
    end

    test "return the error when Binance refuses the order" do
      FakeBinance.answer_with(
        ~s({"code": -2010, "msg": "Account has insufficient balance for requested action."})
      )

      assert {:error, {:binance_error, %{code: -2010}}} =
               Binance.order_limit_buy("BTCUSDT", Decimal.new(1), Decimal.new(1), "id")
    end

    test "return an error when the answer is not from Binance" do
      FakeBinance.answer_with("<html>502 Bad Gateway</html>")

      assert {:error, _reason} =
               Binance.order_limit_buy("BTCUSDT", Decimal.new(1), Decimal.new(1), "id")
    end
  end

  describe "get_order/2" do
    test "returns the current state of the order" do
      FakeBinance.answer_with(@queried_order)

      assert Binance.get_order("BTCUSDT", "trade1-buy") ==
               {:ok,
                %Order{
                  order_id: 28,
                  client_order_id: "trade1-buy",
                  symbol: "BTCUSDT",
                  side: "BUY",
                  type: "LIMIT",
                  time_in_force: "GTC",
                  status: "FILLED",
                  price: Decimal.new("0.10000000"),
                  original_quantity: Decimal.new("1.00000000"),
                  executed_quantity: Decimal.new("1.00000000"),
                  cummulative_quote_quantity: Decimal.new("0.09990000"),
                  time: 1_499_827_319_559,
                  update_time: 1_499_827_320_000
                }}

      assert_received {:request, "GET", "/api/v3/order",
                       %{"symbol" => "BTCUSDT", "origClientOrderId" => "trade1-buy"}}
    end

    test "tells apart an order that does not exist from any other error" do
      FakeBinance.answer_with(~s({"code": -2013, "msg": "Order does not exist."}))
      assert Binance.get_order("BTCUSDT", "trade1-buy") == {:error, :not_found}
    end

    test "returns the other errors as they are" do
      FakeBinance.answer_with(~s({"code": -1003, "msg": "Too many requests."}))

      assert {:error, {:binance_error, %{code: -1003}}} =
               Binance.get_order("BTCUSDT", "trade1-buy")
    end
  end

  describe "fetch_symbol_filters/1" do
    test "asks for one symbol and returns its rules" do
      FakeBinance.answer_with(@exchange_info)

      assert Binance.fetch_symbol_filters("BTCUSDT") ==
               {:ok,
                %{
                  tick_size: Decimal.new("0.01000000"),
                  step_size: Decimal.new("0.00001000"),
                  min_notional: Decimal.new("5.00000000")
                }}

      assert_received {:request, "GET", "/api/v3/exchangeInfo", %{"symbol" => "BTCUSDT"}}
    end

    test "knows the name that Binance US gives to the minimum value" do
      FakeBinance.answer_with(String.replace(@exchange_info, ~s("NOTIONAL"), ~s("MIN_NOTIONAL")))

      assert {:ok, %{min_notional: min_notional}} = Binance.fetch_symbol_filters("BTCUSDT")
      assert min_notional == Decimal.new("5.00000000")
    end

    test "returns the error when the symbol does not exist" do
      FakeBinance.answer_with(~s({"code": -1121, "msg": "Invalid symbol."}))

      assert {:error, {:binance_error, %{code: -1121}}} = Binance.fetch_symbol_filters("NOPE")
    end
  end

  describe "fetch_symbols/0" do
    test "returns the names of the symbols" do
      FakeBinance.answer_with(@exchange_info)

      assert Binance.fetch_symbols() == {:ok, ["BTCUSDT"]}
    end

    test "returns the error when Binance does not answer" do
      # Without FakeBinance the address in config/test.exs has no server.
      assert {:error, {:http_error, _reason}} = Binance.fetch_symbols()
    end
  end
end
