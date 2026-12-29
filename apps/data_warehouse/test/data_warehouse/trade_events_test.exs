defmodule DataWarehouse.TradeEventsTest do
  use DataWarehouse.DataCase, async: true

  alias DataWarehouse.TradeEvents

  @day_start DateTime.to_unix(~U[2026-12-01 00:00:00.000Z], :millisecond)
  @day_end DateTime.to_unix(~U[2026-12-01 23:59:59.999Z], :millisecond)

  defp store(changes), do: {:ok, _row} = changes |> trade_event() |> TradeEvents.store()

  defp stored_on_the_day do
    {:ok, events} =
      Repo.transact(fn ->
        {:ok, "BTCUSDT" |> TradeEvents.stream(~D[2026-12-01], ~D[2026-12-02]) |> Enum.to_list()}
      end)

    events
  end

  test "last_price/1 is the price of the last trade of the symbol" do
    assert TradeEvents.last_price("BTCUSDT") == nil

    store(trade_time: @day_start + 1, trade_id: 7, price: Decimal.new("101"))
    store(trade_time: @day_start + 1, trade_id: 6, price: Decimal.new("102"))
    store(trade_time: @day_start, trade_id: 8, price: Decimal.new("103"))
    store(trade_time: @day_start + 2, symbol: "ETHUSDT", price: Decimal.new("104"))
    # As old versions stored the simulated orders.
    store(trade_time: @day_start + 2, event_type: "LIMIT", price: Decimal.new("105"))

    assert TradeEvents.last_price("BTCUSDT") == Decimal.new("101")
  end

  test "gives back the trades as they were stored" do
    # Ids like this one do not fit in 4 bytes.
    event = trade_event(trade_id: 7_075_732_209, trade_time: @day_start)
    {:ok, _row} = TradeEvents.store(event)

    assert stored_on_the_day() == [event]
  end

  test "gives them in the order in which they happened" do
    store(trade_id: 3, trade_time: @day_start + 1)
    store(trade_id: 10, trade_time: @day_start)
    store(trade_id: 9, trade_time: @day_start)
    store(trade_id: 4, trade_time: @day_start + 2)

    assert Enum.map(stored_on_the_day(), & &1.trade_id) == [9, 10, 3, 4]
  end

  test "has the first day, but not the last one" do
    store(trade_id: 1, trade_time: @day_start - 1)
    store(trade_id: 2, trade_time: @day_start)
    store(trade_id: 3, trade_time: @day_end)
    store(trade_id: 4, trade_time: @day_end + 1)

    assert Enum.map(stored_on_the_day(), & &1.trade_id) == [2, 3]
  end

  test "leaves out the other symbols and the simulated orders of old versions" do
    store(trade_time: @day_start, symbol: "ETHUSDT")
    store(trade_time: @day_start, event_type: "LIMIT")

    assert stored_on_the_day() == []
  end
end
