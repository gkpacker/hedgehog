defmodule DataWarehouseTest do
  use DataWarehouse.DataCase, async: false

  import ExUnit.CaptureLog

  alias Core.PubSub
  alias DataWarehouse.{Orders, Schema, SubscriberSettings, TradeEvents}

  setup do
    on_exit(fn ->
      for topic <- SubscriberSettings.started() do
        [stream, symbol] = String.split(topic, ":")
        DataWarehouse.stop_storing(stream, symbol)
      end
    end)
  end

  # Returns after the worker handled the message.
  defp broadcast(message, worker) do
    PubSub.broadcast(message)
    :sys.get_state(worker)
  end

  describe "start_storing/2" do
    test "stores the trades of the market" do
      assert {:ok, worker} = DataWarehouse.start_storing("trade_events", "BTCUSDT")

      broadcast(trade_event(trade_id: 7_075_732_209), worker)
      broadcast(trade_event(symbol: "ETHUSDT"), worker)

      assert [%{symbol: "BTCUSDT", trade_id: 7_075_732_209}] = Repo.all(Schema.TradeEvent)
    end

    test "stores the last state of each order" do
      assert {:ok, worker} = DataWarehouse.start_storing("orders", "BTCUSDT")

      broadcast(order(status: "NEW"), worker)
      broadcast(order(status: "FILLED"), worker)

      assert [%{status: "FILLED"}] = Repo.all(Schema.Order)
    end

    test "accepts any case, and a topic that is already stored" do
      {:ok, worker} = DataWarehouse.start_storing("orders", "BTCUSDT")

      assert DataWarehouse.start_storing("ORDERS", "btcusdt") == {:ok, worker}
      assert [%{topic: "orders:BTCUSDT"}] = Repo.all(Schema.SubscriberSettings)
    end

    test "refuses a stream that does not exist" do
      assert DataWarehouse.start_storing("candles", "BTCUSDT") == {:error, :unknown_stream}
      assert Repo.all(Schema.SubscriberSettings) == []
    end

    test "goes on after a message that the database refuses" do
      {:ok, worker} = DataWarehouse.start_storing("trade_events", "BTCUSDT")

      # Postgres does not accept a zero byte in a text.
      log = capture_log(fn -> broadcast(trade_event(event_type: "trade\0"), worker) end)
      assert log =~ "Lost a message of trade_events:BTCUSDT"

      broadcast(trade_event(trade_id: 2), worker)
      assert [%{trade_id: 2}] = Repo.all(Schema.TradeEvent)
    end

    test "goes on after a message for which it gets no connection to the database" do
      {:ok, worker} = DataWarehouse.start_storing("trade_events", "BTCUSDT")

      # The tests have one connection, and nobody else gets it inside this function.
      log = capture_log(fn -> Repo.checkout(fn -> broadcast(trade_event(), worker) end) end)
      assert log =~ "Lost a message of trade_events:BTCUSDT"

      broadcast(trade_event(trade_id: 2), worker)
      assert [%{trade_id: 2}] = Repo.all(Schema.TradeEvent)
    end
  end

  describe "stop_storing/2" do
    test "stops the worker and turns the topic off" do
      {:ok, worker} = DataWarehouse.start_storing("orders", "BTCUSDT")

      assert {:ok, %{topic: "orders:BTCUSDT", status: :off}} =
               DataWarehouse.stop_storing("orders", "btcusdt")

      refute Process.alive?(worker)
    end

    test "refuses a stream that does not exist" do
      assert DataWarehouse.stop_storing("candles", "BTCUSDT") == {:error, :unknown_stream}
    end
  end

  test "estimate_profits_since_minutes_ago/2 leaves out what is older" do
    minutes_ago = fn minutes ->
      NaiveDateTime.add(NaiveDateTime.utc_now(:second), -minutes, :minute)
    end

    for {id, side, price, minutes} <- [
          {"recent-buy", "BUY", "100", 4},
          {"recent-sell", "SELL", "110", 4},
          {"unsold-buy", "BUY", "100", 4},
          {"old-buy", "BUY", "7", 6},
          {"old-sell", "SELL", "8", 6}
        ] do
      {:ok, row} =
        Orders.store(
          order(
            order_id: System.unique_integer([:positive]),
            client_order_id: id,
            side: side,
            status: "FILLED",
            price: Decimal.new(price)
          )
        )

      row |> Ecto.Changeset.change(updated_at: minutes_ago.(minutes)) |> Repo.update!()
    end

    {:ok, _row} = TradeEvents.store(trade_event(price: Decimal.new("90")))

    assert %{trades: 1} =
             profit = DataWarehouse.estimate_profits_since_minutes_ago("btcusdt", 5)

    # 2 * (110 * 0.99925 - 100 * 1.00075) and 2 * (90 * 0.99925 - 100 * 1.00075)
    assert Decimal.equal?(profit.earned, "19.685")
    assert Decimal.equal?(profit.unsold, "-20.285")
  end
end
