defmodule DataWarehouse.PublisherTest do
  use DataWarehouse.DataCase, async: false

  alias Core.PubSub
  alias DataWarehouse.{Publisher, TradeEvents}

  @day_start DateTime.to_unix(~U[2026-12-01 00:00:00.000Z], :millisecond)

  setup do
    events = for i <- 1..3, do: trade_event(trade_id: i, trade_time: @day_start + i)
    for event <- Enum.reverse(events), do: {:ok, _row} = TradeEvents.store(event)
    PubSub.subscribe("trade_events:BTCUSDT")

    %{events: events}
  end

  defp replay(symbol, interval) do
    options = %{
      type: :trade_events,
      symbol: symbol,
      from: "2026-12-01",
      to: "2026-12-02",
      interval: interval
    }

    pid = start_supervised!({Publisher, options})
    ref = Process.monitor(pid)
    assert_receive {:DOWN, ^ref, :process, ^pid, reason} when reason in [:normal, :noproc]
  end

  test "broadcasts the stored trades in order", %{events: [first, second, third]} do
    replay("btcusdt", 0)

    assert {:messages, [^first, ^second, ^third]} = Process.info(self(), :messages)
  end

  test "waits between the trades" do
    started_at = System.monotonic_time(:millisecond)
    replay("BTCUSDT", 20)

    assert System.monotonic_time(:millisecond) - started_at >= 60
  end
end
