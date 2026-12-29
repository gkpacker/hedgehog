defmodule Naive.Trader do
  @moduledoc """
  Runs one trade: buys a little below the market price, waits for the purchase, sells
  with the profit in the settings, waits for the sale and finishes. `Naive.Leader`
  starts the next trade.

  The prices do not say which order they filled, so the trader asks the exchange about
  its order every few seconds. It asks at once when the exchange announces the order,
  which `BinanceMock` does and Binance does not.

  A request that failed may still have created the order. The trader chooses the ids of
  its two orders, so before it repeats a request it asks whether that order exists. It
  asks only after the time that the exchange has to accept the request, because until
  then the answer may change. This way it never buys or sells twice.
  """

  use GenServer, restart: :temporary

  alias Core.Exchange.Order
  alias Core.{PubSub, TradeEvent}
  alias Naive.{Leader, Strategy}

  require Logger

  @check_interval_ms 5_000

  # Binance refuses a request that arrives 5 seconds late, and takes up to 10 seconds to
  # process one.
  @failed_request_wait_ms 30_000

  defmodule State do
    @moduledoc false

    alias Core.Exchange.Order

    # `buy_order` is `:unconfirmed` when the exchange may have a purchase that the
    # trader does not know about.
    @type t :: %__MODULE__{
            id: String.t(),
            symbol: String.t(),
            budget: Decimal.t(),
            buy_down_interval: Decimal.t(),
            profit_interval: Decimal.t(),
            rebuy_interval: Decimal.t(),
            tick_size: Decimal.t(),
            step_size: Decimal.t(),
            buy_order: Order.t() | :unconfirmed | nil,
            sell_order: Order.t() | nil,
            rebuy_notified: boolean,
            check_timer: reference | nil
          }

    @enforce_keys [
      :id,
      :symbol,
      :budget,
      :buy_down_interval,
      :profit_interval,
      :rebuy_interval,
      :tick_size,
      :step_size
    ]

    defstruct @enforce_keys ++ [:buy_order, :sell_order, :check_timer, rebuy_notified: false]
  end

  @doc "The `id` must be new, because the ids of the orders come from it."
  @spec start_link(State.t()) :: GenServer.on_start()
  def start_link(%State{} = state), do: GenServer.start_link(__MODULE__, state)

  @doc "The state with which a trader that crashed can start again."
  @spec recover(State.t()) :: State.t()
  def recover(%State{buy_order: nil} = state), do: %{state | buy_order: :unconfirmed}
  def recover(%State{} = state), do: state

  @doc "Finishes the trader now if it did not buy. Otherwise it goes on until it sells."
  @spec stop_if_idle(pid) :: :ok
  def stop_if_idle(trader), do: GenServer.cast(trader, :stop_if_idle)

  @impl true
  def init(%State{symbol: symbol} = state) do
    Logger.info("Starting trader #{state.id} for #{symbol}")

    PubSub.subscribe(PubSub.topic(:trade_events, symbol))
    PubSub.subscribe(PubSub.topic(:filled_orders, symbol))

    {:ok, schedule_check(state)}
  end

  @impl true
  def handle_cast(:stop_if_idle, %State{buy_order: nil} = state), do: {:stop, :normal, state}
  def handle_cast(:stop_if_idle, %State{} = state), do: {:noreply, state}

  @impl true
  def handle_info(%TradeEvent{price: price}, %State{buy_order: nil} = state) do
    buy(state, price)
  end

  def handle_info(
        %TradeEvent{price: price},
        %State{buy_order: %Order{} = buy_order, rebuy_notified: false} = state
      ) do
    if Strategy.rebuy?(price, buy_order.price, state.rebuy_interval) do
      Logger.info("Trader #{state.id} asks for one more trader for #{state.symbol}")
      state = %{state | rebuy_notified: true}
      Leader.rebuy(state)

      {:noreply, state}
    else
      {:noreply, state}
    end
  end

  def handle_info(%TradeEvent{}, %State{} = state), do: {:noreply, state}

  def handle_info({:order_filled, client_order_id}, %State{} = state) do
    # The orders of the other traders of the symbol are announced here too.
    if client_order_id == current_order_id(state), do: check_order(state), else: {:noreply, state}
  end

  def handle_info(:check, %State{} = state) do
    with {:noreply, state} <- check_order(state), do: {:noreply, schedule_check(state)}
  end

  defp buy(state, price) do
    buy_price = Strategy.buy_price(price, state.buy_down_interval, state.tick_size)
    quantity = Strategy.quantity(state.budget, price, state.step_size)
    order_id = current_order_id(state)

    case exchange().order_limit_buy(state.symbol, quantity, buy_price, order_id) do
      {:ok, order} ->
        state |> put_order(order) |> continue()

      {:error, reason} ->
        log_error(state, "could not buy #{quantity} at #{buy_price}", reason)
        {:noreply, schedule_check(%{state | buy_order: :unconfirmed})}
    end
  end

  defp sell(%State{buy_order: %Order{original_quantity: quantity} = buy_order} = state) do
    sell_price = Strategy.sell_price(buy_order.price, state.profit_interval, state.tick_size)
    order_id = current_order_id(state)

    case exchange().order_limit_sell(state.symbol, quantity, sell_price, order_id) do
      {:ok, order} ->
        state |> put_order(order) |> continue()

      {:error, reason} ->
        log_error(state, "could not sell #{quantity} at #{sell_price}", reason)
        {:noreply, schedule_check(state)}
    end
  end

  defp check_order(%State{buy_order: nil} = state), do: {:noreply, state}

  defp check_order(%State{} = state) do
    order_id = current_order_id(state)

    case exchange().get_order(state.symbol, order_id) do
      {:ok, order} ->
        state |> put_order(order) |> continue()

      {:error, :not_found} ->
        order_not_found(state)

      {:error, reason} ->
        log_error(state, "could not check the order #{order_id}", reason)
        {:noreply, state}
    end
  end

  # The purchase did not reach the exchange. The leader starts another trader, with the
  # settings of that moment.
  defp order_not_found(%State{buy_order: :unconfirmed} = state), do: {:stop, :normal, state}

  # The sale did not reach the exchange.
  defp order_not_found(%State{buy_order: %Order{status: "FILLED"}, sell_order: nil} = state) do
    sell(state)
  end

  defp order_not_found(%State{} = state) do
    log_error(state, "lost the order #{current_order_id(state)}", :not_found)
    {:noreply, state}
  end

  # Takes the next step that the orders allow.
  defp continue(%State{sell_order: %Order{status: "FILLED"}} = state), do: {:stop, :normal, state}
  defp continue(%State{sell_order: %Order{}} = state), do: {:noreply, state}
  defp continue(%State{buy_order: %Order{status: "FILLED"}} = state), do: sell(state)
  defp continue(%State{} = state), do: {:noreply, state}

  # The order that the trade needs now. Binance takes up to 36 characters.
  defp current_order_id(%State{buy_order: %Order{status: "FILLED"}, id: id}), do: "#{id}-sell"
  defp current_order_id(%State{id: id}), do: "#{id}-buy"

  defp put_order(%State{buy_order: order} = state, order), do: state
  defp put_order(%State{sell_order: order} = state, order), do: state

  defp put_order(%State{} = state, %Order{} = order) do
    Logger.info(
      "Trader #{state.id}: #{order.side} #{order.original_quantity} #{order.symbol} " <>
        "at #{order.price} is #{order.status}"
    )

    state =
      case order.side do
        "BUY" -> %{state | buy_order: order}
        "SELL" -> %{state | sell_order: order}
      end

    # First the leader, which starts the trader again from this state if it crashes.
    Leader.trader_updated(state)
    PubSub.broadcast(order)

    state
  end

  defp log_error(state, what, reason) do
    Logger.error("Trader #{state.id} of #{state.symbol} #{what}: #{inspect(reason)}")
  end

  # There is one check at a time. Otherwise a check that was due during a request that
  # failed would come right after it, which is too early.
  defp schedule_check(%State{check_timer: timer} = state) do
    if timer, do: Process.cancel_timer(timer)

    receive do
      :check -> :ok
    after
      0 -> :ok
    end

    %{state | check_timer: Process.send_after(self(), :check, check_interval(state))}
  end

  # In these two states the last request failed, or the trader crashed during it.
  defp check_interval(%State{buy_order: :unconfirmed}), do: @failed_request_wait_ms

  defp check_interval(%State{buy_order: %Order{status: "FILLED"}, sell_order: nil}),
    do: @failed_request_wait_ms

  defp check_interval(%State{}), do: @check_interval_ms

  defp exchange, do: Application.fetch_env!(:naive, :exchange)
end
