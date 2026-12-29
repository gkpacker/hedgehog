defmodule DataWarehouse.Orders do
  @moduledoc "Stores the orders of the bot and estimates what they earn."

  import Ecto.Query, only: [from: 2]

  alias Core.Exchange.{Fee, Order}
  alias DataWarehouse.{Repo, Schema}

  @typedoc """
  After the fees, in the currency of the prices:

    * `trades` is how many trades finished and `earned` is the profit of them.
    * `unsold` is what selling the other purchases at the last price would add. It is `nil`
      when there is no price.
  """
  @type profit :: %{
          trades: non_neg_integer,
          earned: Decimal.t(),
          unsold: Decimal.t() | nil
        }

  @doc "Stores the order, over what was stored for it before."
  @spec store(Order.t()) :: {:ok, Schema.Order.t()} | {:error, Ecto.Changeset.t()}
  def store(%Order{} = order) do
    Repo.insert(struct!(Schema.Order, Map.from_struct(order)),
      on_conflict: {:replace_all_except, [:symbol, :order_id, :inserted_at]},
      conflict_target: [:symbol, :order_id]
    )
  end

  @doc "The profit of the purchases that were filled since a moment."
  @spec estimate_profit(String.t(), NaiveDateTime.t(), Decimal.t() | nil) :: profit
  def estimate_profit(symbol, since, last_price) do
    {unsold, finished} = symbol |> trades_since(since) |> Enum.split_with(&is_nil(&1.sell_price))

    %{
      trades: length(finished),
      earned: sum_profits(finished),
      unsold: sum_unsold(unsold, last_price)
    }
  end

  defp sum_unsold([], _last_price), do: Decimal.new(0)
  defp sum_unsold(_trades, nil), do: nil

  defp sum_unsold(trades, last_price) do
    trades |> Enum.map(&%{&1 | sell_price: last_price}) |> sum_profits()
  end

  defp trades_since(symbol, since) do
    Repo.all(
      from(buy in Schema.Order,
        left_join: sell in Schema.Order,
        on: sell.symbol == buy.symbol and sell.status == "FILLED",
        on: sell.client_order_id == fragment("replace(?, '-buy', '-sell')", buy.client_order_id),
        # Old versions stored orders with other ids, which do not tell their trade.
        where: buy.symbol == ^symbol and like(buy.client_order_id, "%-buy"),
        where: buy.status == "FILLED" and buy.updated_at >= ^since,
        select: %{
          quantity: buy.original_quantity,
          buy_price: buy.price,
          sell_price: sell.price
        }
      )
    )
  end

  defp sum_profits(trades) do
    for trade <- trades, reduce: Decimal.new(0) do
      sum ->
        trade.quantity
        |> Fee.profit(trade.buy_price, trade.sell_price, Fee.default())
        |> Decimal.add(sum)
    end
  end
end
