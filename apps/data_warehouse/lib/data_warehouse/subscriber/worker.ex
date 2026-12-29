defmodule DataWarehouse.Subscriber.Worker do
  @moduledoc "Stores each message of a topic."

  use GenServer

  alias Core.Exchange.Order
  alias Core.{PubSub, TradeEvent}
  alias DataWarehouse.{Orders, TradeEvents}

  require Logger

  def start_link(topic) do
    GenServer.start_link(__MODULE__, topic, name: Core.Registry.name(__MODULE__, topic))
  end

  @impl true
  def init(topic) do
    PubSub.subscribe(topic)

    {:ok, topic}
  end

  @impl true
  def handle_info(message, topic) do
    store(message, topic)

    {:noreply, topic}
  end

  # What the database refuses, or misses while it is down, is lost. The worker must go
  # on, because a few crashes in a row would stop the storage of all the topics.
  defp store(message, topic) do
    {:ok, _row} = insert(message)
  rescue
    error in [DBConnection.ConnectionError, Postgrex.Error] ->
      Logger.error("Lost a message of #{topic}: #{Exception.message(error)}")
  end

  defp insert(%TradeEvent{} = event), do: TradeEvents.store(event)
  defp insert(%Order{} = order), do: Orders.store(order)
end
