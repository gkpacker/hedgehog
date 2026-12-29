defmodule Core.PubSubTest do
  use ExUnit.Case, async: true

  alias Core.Exchange.Order
  alias Core.{PubSub, TradeEvent}

  @order %Order{
    order_id: 7,
    client_order_id: "trade1-buy",
    symbol: "PUBSUB1",
    side: "BUY",
    status: "NEW",
    price: Decimal.new(10),
    original_quantity: Decimal.new(2)
  }

  test "a topic only gets its own kind of message, for its own symbol" do
    event = %TradeEvent{symbol: "PUBSUB1", price: Decimal.new(10)}

    PubSub.subscribe("trade_events:PUBSUB1")
    PubSub.broadcast(@order)
    PubSub.broadcast_filled(@order)
    PubSub.broadcast(%{event | symbol: "PUBSUB2"})
    PubSub.broadcast(event)

    assert_received ^event
    refute_received _anything_else
  end

  test "an order goes to the topic of the orders, and its filling to another one" do
    order = @order

    PubSub.subscribe("orders:PUBSUB1")
    PubSub.broadcast_filled(order)
    PubSub.broadcast(order)

    assert_received ^order
    refute_received _anything_else

    PubSub.subscribe("filled_orders:PUBSUB1")
    PubSub.broadcast_filled(order)

    assert_received {:order_filled, "trade1-buy"}
    refute_received _anything_else
  end
end
