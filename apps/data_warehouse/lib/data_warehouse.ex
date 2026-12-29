defmodule DataWarehouse do
  @moduledoc """
  Stores the trades of the market and the orders of the bot. The topics that are on
  start again with the application.

  `DataWarehouse.Publisher` replays the stored trades.
  """

  alias DataWarehouse.{Orders, TradeEvents}
  alias DataWarehouse.Schema.SubscriberSettings
  alias DataWarehouse.Subscriber.DynamicSupervisor

  @streams ["trade_events", "orders"]

  @doc """
  Starts to store a stream of the symbol: `"trade_events"` or `"orders"`.

      DataWarehouse.start_storing("trade_events", "BTCUSDT")
  """
  @spec start_storing(String.t(), String.t()) :: {:ok, pid} | {:error, term}
  def start_storing(stream, symbol) do
    with {:ok, topic} <- topic(stream, symbol), do: DynamicSupervisor.start_worker(topic)
  end

  @spec stop_storing(String.t(), String.t()) ::
          {:ok, SubscriberSettings.t()} | {:error, :unknown_stream}
  def stop_storing(stream, symbol) do
    with {:ok, topic} <- topic(stream, symbol), do: DynamicSupervisor.stop_worker(topic)
  end

  @doc """
  The profit of the purchases that were filled in the last minutes. It needs both streams of
  the symbol: the orders, and the trades of the market for the last price.
  """
  @spec estimate_profits_since_minutes_ago(String.t(), non_neg_integer) :: Orders.profit()
  def estimate_profits_since_minutes_ago(symbol, minutes_ago) do
    symbol = String.upcase(symbol)
    since = NaiveDateTime.add(NaiveDateTime.utc_now(), -minutes_ago, :minute)

    Orders.estimate_profit(symbol, since, TradeEvents.last_price(symbol))
  end

  defp topic(stream, symbol) do
    stream = String.downcase(stream)

    if stream in @streams do
      {:ok, "#{stream}:#{String.upcase(symbol)}"}
    else
      {:error, :unknown_stream}
    end
  end
end
