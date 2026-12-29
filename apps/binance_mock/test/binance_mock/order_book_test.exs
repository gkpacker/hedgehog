defmodule BinanceMock.OrderBookTest do
  use ExUnit.Case, async: true

  alias BinanceMock.OrderBook
  alias Core.Exchange.Order

  @now 1_672_515_782_136

  defp book(orders), do: Enum.reduce(orders, %OrderBook{}, &OrderBook.add(&2, &1))

  defp order(side, price, client_order_id) do
    %Order{
      order_id: 1,
      client_order_id: client_order_id,
      symbol: "BTCUSDT",
      side: side,
      status: "NEW",
      price: Decimal.new(price),
      original_quantity: Decimal.new("0.5"),
      executed_quantity: Decimal.new(0),
      cummulative_quote_quantity: Decimal.new(0),
      update_time: 0
    }
  end

  defp filled_ids(book, price) do
    {filled, _book} = OrderBook.fill(book, Decimal.new(price), @now)
    Enum.map(filled, & &1.client_order_id)
  end

  describe "fill/3" do
    test "fills a purchase only when the market trades below its price" do
      book = book([order("BUY", "100", "a")])

      assert filled_ids(book, "100.01") == []
      assert filled_ids(book, "100") == []
      assert filled_ids(book, "99.99") == ["a"]
    end

    test "fills a sale only when the market trades above its price" do
      book = book([order("SELL", "100", "a")])

      assert filled_ids(book, "99.99") == []
      assert filled_ids(book, "100") == []
      assert filled_ids(book, "100.01") == ["a"]
    end

    test "fills all the orders that the price reached, and each one only once" do
      book = book([order("BUY", "100", "a"), order("BUY", "90", "b"), order("BUY", "80", "c")])

      {filled, book} = OrderBook.fill(book, Decimal.new("85"), @now)

      assert filled |> Enum.map(& &1.client_order_id) |> Enum.sort() == ["a", "b"]
      assert filled_ids(book, "85") == []
      assert filled_ids(book, "79") == ["c"]
    end

    test "executes the whole order at its own price" do
      {[filled], _book} =
        OrderBook.fill(book([order("BUY", "100", "a")]), Decimal.new("90"), @now)

      assert filled.status == "FILLED"
      assert filled.executed_quantity == Decimal.new("0.5")
      assert Decimal.equal?(filled.cummulative_quote_quantity, "50")
      assert filled.update_time == @now
    end
  end

  test "fetch/2 finds the orders that are open and the ones that are filled" do
    open = order("BUY", "80", "open")

    {[filled], book} =
      OrderBook.fill(book([open, order("BUY", "100", "b")]), Decimal.new(90), @now)

    assert OrderBook.fetch(book, "open") == {:ok, open}
    assert OrderBook.fetch(book, "b") == {:ok, filled}
    assert OrderBook.fetch(book, "unknown") == {:error, :not_found}
  end
end
