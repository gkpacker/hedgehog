defmodule Core.Exchange.Binance do
  @moduledoc """
  Sends real orders to the Binance in `config :binance, end_point: url`.
  """

  @behaviour Core.Exchange

  # https://github.com/binance/binance-spot-api-docs/blob/master/errors.md
  @no_such_order -2013

  alias Binance.{Market, Trade}
  alias Binance.Structs
  alias Core.Exchange.Order

  @impl true
  def fetch_symbols do
    with {:ok, %{symbols: symbols}} <- Market.get_exchange_info() do
      {:ok, Enum.map(symbols, & &1["symbol"])}
    end
  end

  @impl true
  def fetch_symbol_filters(symbol) do
    case Market.get_exchange_info(symbol: symbol) do
      {:ok, %{symbols: [%{"filters" => filters}]}} ->
        {:ok,
         %{
           tick_size: filter_value(filters, ["PRICE_FILTER"], "tickSize"),
           step_size: filter_value(filters, ["LOT_SIZE"], "stepSize"),
           # The second name is the one of Binance US.
           min_notional: filter_value(filters, ["NOTIONAL", "MIN_NOTIONAL"], "minNotional")
         }}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @impl true
  def order_limit_buy(symbol, quantity, price, client_order_id) do
    order_limit("BUY", symbol, quantity, price, client_order_id)
  end

  @impl true
  def order_limit_sell(symbol, quantity, price, client_order_id) do
    order_limit("SELL", symbol, quantity, price, client_order_id)
  end

  @impl true
  def get_order(symbol, client_order_id) do
    case Trade.get_order(symbol, origClientOrderId: client_order_id) do
      {:ok, response} ->
        order = Structs.Order.new(response)
        {:ok, to_order(order, order.time, order.update_time, order.cummulative_quote_qty)}

      {:error, {:binance_error, %{code: @no_such_order}}} ->
        {:error, :not_found}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp order_limit(side, symbol, quantity, price, client_order_id) do
    params = [
      quantity: to_text(quantity),
      price: to_text(price),
      timeInForce: "GTC",
      newClientOrderId: client_order_id
    ]

    with {:ok, order} <- Trade.post_order(symbol, side, "LIMIT", params) do
      {:ok, to_order(order, order.transact_time, order.transact_time, nil)}
    end
  end

  defp to_order(order, time, update_time, quote_quantity) do
    %Order{
      order_id: order.order_id,
      client_order_id: order.client_order_id,
      symbol: order.symbol,
      side: order.side,
      type: order.type,
      time_in_force: order.time_in_force,
      status: order.status,
      price: Decimal.new(order.price),
      original_quantity: Decimal.new(order.orig_qty),
      executed_quantity: Decimal.new(order.executed_qty),
      cummulative_quote_quantity: quote_quantity && Decimal.new(quote_quantity),
      time: time,
      update_time: update_time
    }
  end

  defp filter_value(filters, types, key) do
    filters
    |> Enum.find(&(&1["filterType"] in types))
    |> Map.fetch!(key)
    |> Decimal.new()
  end

  # Binance rejects numbers such as "1E-4".
  defp to_text(number), do: Decimal.to_string(number, :normal)
end
