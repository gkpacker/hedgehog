defmodule BinanceMock.OrderBook do
  @moduledoc """
  The simulated orders of one symbol.
  """

  alias Core.Exchange.Order

  # The key of `filled` is the client order id.
  @type t :: %__MODULE__{open: [Order.t()], filled: %{String.t() => Order.t()}}

  defstruct open: [], filled: %{}

  @spec add(t, Order.t()) :: t
  def add(%__MODULE__{open: open} = book, %Order{} = order) do
    %{book | open: [order | open]}
  end

  @doc """
  Fills the orders that a trade at `price` goes past, and returns them.

  A trade at exactly the price of an order does not fill it: in the market, other
  orders at that price may come first.
  """
  @spec fill(t, Decimal.t(), integer) :: {[Order.t()], t}
  def fill(%__MODULE__{} = book, price, time) do
    {reached, open} = Enum.split_with(book.open, &reached?(&1, price))
    filled = Enum.map(reached, &fill_order(&1, time))
    by_id = Map.new(filled, &{&1.client_order_id, &1})

    {filled, %{book | open: open, filled: Map.merge(book.filled, by_id)}}
  end

  @spec fetch(t, String.t()) :: {:ok, Order.t()} | {:error, :not_found}
  def fetch(%__MODULE__{open: open, filled: filled}, client_id) do
    case Map.get(filled, client_id) || Enum.find(open, &(&1.client_order_id == client_id)) do
      nil -> {:error, :not_found}
      order -> {:ok, order}
    end
  end

  defp reached?(%Order{side: "BUY"} = order, price), do: Decimal.lt?(price, order.price)
  defp reached?(%Order{side: "SELL"} = order, price), do: Decimal.gt?(price, order.price)

  defp fill_order(%Order{} = order, time) do
    %{
      order
      | status: "FILLED",
        executed_quantity: order.original_quantity,
        cummulative_quote_quantity: Decimal.mult(order.price, order.original_quantity),
        update_time: time
    }
  end
end
