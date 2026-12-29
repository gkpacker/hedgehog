defmodule DataWarehouse.DataCase do
  @moduledoc "For the tests that use the database. What a test writes is undone at its end."

  use ExUnit.CaseTemplate

  alias Core.Exchange.Order
  alias Core.TradeEvent
  alias Ecto.Adapters.SQL.Sandbox

  using do
    quote do
      import DataWarehouse.DataCase

      alias Core.Exchange.Order
      alias Core.TradeEvent
      alias DataWarehouse.Repo
    end
  end

  setup tags do
    owner = Sandbox.start_owner!(DataWarehouse.Repo, shared: not tags[:async])
    on_exit(fn -> Sandbox.stop_owner(owner) end)
  end

  def trade_event(changes \\ []) do
    struct!(
      %TradeEvent{
        event_type: "trade",
        event_time: 1_672_515_782_136,
        symbol: "BTCUSDT",
        trade_id: 1,
        price: Decimal.new("48589.13000000"),
        quantity: Decimal.new("0.00196000"),
        trade_time: 1_672_515_782_130,
        buyer_market_maker: true
      },
      changes
    )
  end

  def order(changes \\ []) do
    struct!(
      %Order{
        order_id: 1,
        client_order_id: "trade1-buy",
        symbol: "BTCUSDT",
        side: "BUY",
        type: "LIMIT",
        time_in_force: "GTC",
        status: "NEW",
        price: Decimal.new("100.00"),
        original_quantity: Decimal.new("2.000"),
        executed_quantity: Decimal.new("0"),
        cummulative_quote_quantity: Decimal.new("0"),
        time: 1_672_515_782_130,
        update_time: 1_672_515_782_130
      },
      changes
    )
  end
end
