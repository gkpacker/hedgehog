defmodule Core.PubSub do
  @moduledoc """
  The messages that the apps exchange, in one topic of each kind per symbol:

    * `"trade_events:BTCUSDT"` has a `Core.TradeEvent` for each trade in the market.
    * `"orders:BTCUSDT"` has a `Core.Exchange.Order` each time the bot places an order
      or sees one change.
    * `"filled_orders:BTCUSDT"` has `{:order_filled, client_order_id}` when an exchange
      knows that it filled an order. See `Core.Exchange`.
  """

  alias Core.Exchange.Order
  alias Core.TradeEvent

  @type kind :: :trade_events | :orders | :filled_orders

  @spec topic(kind, String.t()) :: String.t()
  def topic(kind, symbol) when kind in [:trade_events, :orders, :filled_orders] do
    "#{kind}:#{symbol}"
  end

  @doc "Sends the messages of the topic to the process that calls it."
  @spec subscribe(String.t()) :: :ok
  def subscribe(topic) do
    :ok = Phoenix.PubSub.subscribe(__MODULE__, topic)
  end

  @spec broadcast(TradeEvent.t() | Order.t()) :: :ok
  def broadcast(%TradeEvent{symbol: symbol} = event), do: send_to(:trade_events, symbol, event)
  def broadcast(%Order{symbol: symbol} = order), do: send_to(:orders, symbol, order)

  @spec broadcast_filled(Order.t()) :: :ok
  def broadcast_filled(%Order{symbol: symbol, client_order_id: client_order_id}) do
    send_to(:filled_orders, symbol, {:order_filled, client_order_id})
  end

  defp send_to(kind, symbol, message) do
    :ok = Phoenix.PubSub.broadcast(__MODULE__, topic(kind, symbol), message)
  end
end
