defmodule DataWarehouse.OrdersTest do
  use DataWarehouse.DataCase, async: true

  alias DataWarehouse.{Orders, Schema}

  @earlier ~N[2026-12-24 09:59:59]
  @since ~N[2026-12-24 10:00:00]

  # Stores an order that was placed and last changed at these moments.
  defp store(changes, inserted_at \\ @since, updated_at \\ @since) do
    order = order([order_id: System.unique_integer([:positive])] ++ changes)
    {:ok, row} = Orders.store(order)

    row
    |> Ecto.Changeset.change(inserted_at: inserted_at, updated_at: updated_at)
    |> Repo.update!()

    order
  end

  defp buy(trade, status, price \\ "100") do
    [client_order_id: trade <> "-buy", side: "BUY", status: status, price: Decimal.new(price)]
  end

  defp sell(trade, status, price \\ "110") do
    [client_order_id: trade <> "-sell", side: "SELL", status: status, price: Decimal.new(price)]
  end

  defp profit(last_price \\ Decimal.new("90")) do
    Orders.estimate_profit("BTCUSDT", @since, last_price)
  end

  defp assert_profit(profit, trades, earned, unsold) do
    assert %{trades: ^trades} = profit
    assert Decimal.equal?(profit.earned, earned)
    assert Decimal.equal?(profit.unsold, unsold)
  end

  describe "store/1" do
    test "keeps every field of the order" do
      order = order()
      {:ok, _row} = Orders.store(order)

      assert [row] = Repo.all(Schema.Order)
      assert Map.take(row, Map.keys(Map.from_struct(order))) == Map.from_struct(order)
    end

    test "writes over the last state, but keeps when the order was placed" do
      order = store([status: "NEW"], @earlier, @earlier)

      {:ok, _row} =
        Orders.store(%{order | status: "FILLED", executed_quantity: Decimal.new("2.000")})

      assert [row] = Repo.all(Schema.Order)
      assert row.status == "FILLED"
      assert row.executed_quantity == Decimal.new("2.000")
      assert row.inserted_at == @earlier
      assert NaiveDateTime.after?(row.updated_at, @earlier)
    end

    test "keeps the orders of two symbols that have the same id" do
      Orders.store(order(order_id: 7, symbol: "BTCUSDT"))
      Orders.store(order(order_id: 7, symbol: "ETHUSDT"))

      assert Schema.Order |> Repo.all() |> Enum.map(& &1.symbol) |> Enum.sort() ==
               ["BTCUSDT", "ETHUSDT"]
    end
  end

  # Each order is of 2.000, and each one pays a fee of 0.075%.
  describe "estimate_profit/3" do
    test "adds what the finished trades earned" do
      store(buy("trade1", "FILLED", "100"))
      store(sell("trade1", "FILLED", "110"))
      # 2 * (110 * 0.99925 - 100 * 1.00075)
      assert_profit(profit(), 1, "19.685", 0)

      store(buy("trade2", "FILLED", "100"))
      store(sell("trade2", "FILLED", "95.5"))
      # 2 * (95.5 * 0.99925 - 100 * 1.00075) = -9.29325
      assert_profit(profit(), 2, "10.39175", 0)
    end

    test "values at the last price a purchase that was not sold" do
      store(buy("without-sale", "FILLED"))

      for status <- ["NEW", "PARTIALLY_FILLED", "CANCELED"] do
        store(buy(status, "FILLED"))
        store(sell(status, status))
      end

      # 2 * (90 * 0.99925 - 100 * 1.00075) = -20.285 for each of the four.
      assert_profit(profit(Decimal.new("90")), 0, 0, "-81.14")
    end

    test "does not know the value of a purchase without a price" do
      assert_profit(profit(nil), 0, 0, 0)

      store(buy("trade1", "FILLED"))
      assert %{trades: 0, unsold: nil} = profit(nil)
    end

    test "ignores a purchase that was not filled" do
      for status <- ["NEW", "PARTIALLY_FILLED", "CANCELED"], do: store(buy(status, status))

      assert_profit(profit(), 0, 0, 0)
    end

    test "counts a trade by when its purchase was filled" do
      later = NaiveDateTime.add(@since, 1)
      store(buy("trade1", "FILLED"), @earlier, @since)
      store(sell("trade1", "FILLED"), later, later)
      assert_profit(profit(), 1, "19.685", 0)

      store(buy("trade2", "FILLED"), @earlier, @earlier)
      store(sell("trade2", "FILLED"), later, later)
      assert_profit(profit(), 1, "19.685", 0)
    end

    test "ignores the other symbols" do
      store([symbol: "ETHUSDT"] ++ buy("trade1", "FILLED"))
      store([symbol: "ETHUSDT"] ++ sell("trade1", "FILLED"))
      assert_profit(profit(), 0, 0, 0)

      # The same trade id, but only the other symbol sold.
      store(buy("trade1", "FILLED"))
      assert_profit(profit(), 0, 0, "-20.285")
    end

    test "ignores the orders of old versions, whose ids do not tell their trade" do
      store([client_order_id: "C87C1F"] ++ Keyword.delete(buy("", "FILLED"), :client_order_id))

      assert_profit(profit(), 0, 0, 0)
    end
  end
end
