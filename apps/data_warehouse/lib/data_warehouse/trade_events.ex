defmodule DataWarehouse.TradeEvents do
  @moduledoc "Stores the trades of the market and reads them back."

  import Ecto.Query, only: [from: 2]

  alias Core.TradeEvent
  alias DataWarehouse.{Repo, Schema}

  @spec store(TradeEvent.t()) :: {:ok, Schema.TradeEvent.t()} | {:error, Ecto.Changeset.t()}
  def store(%TradeEvent{} = event) do
    Schema.TradeEvent |> struct!(Map.from_struct(event)) |> Repo.insert()
  end

  @doc """
  The trades of the symbol from `from` until before `to`, in the order in which they
  happened. As any `Ecto.Repo` stream, it must run inside a transaction.
  """
  @spec stream(String.t(), Date.t(), Date.t()) :: Enumerable.t(TradeEvent.t())
  def stream(symbol, from, to) do
    query =
      from(e in Schema.TradeEvent,
        # Old versions also stored the simulated orders here, with the type "LIMIT".
        where: e.symbol == ^symbol and e.event_type == "trade",
        where: e.trade_time >= ^to_ms(from) and e.trade_time < ^to_ms(to),
        order_by: [e.trade_time, e.trade_id]
      )

    query |> Repo.stream() |> Stream.map(&to_event/1)
  end

  @doc "The price of the last trade that was stored."
  @spec last_price(String.t()) :: Decimal.t() | nil
  def last_price(symbol) do
    Repo.one(
      from(e in Schema.TradeEvent,
        where: e.symbol == ^symbol and e.event_type == "trade",
        order_by: [desc: e.trade_time, desc: e.trade_id],
        limit: 1,
        select: e.price
      )
    )
  end

  defp to_event(row), do: struct(TradeEvent, Map.from_struct(row))

  defp to_ms(date), do: date |> DateTime.new!(~T[00:00:00]) |> DateTime.to_unix(:millisecond)
end
