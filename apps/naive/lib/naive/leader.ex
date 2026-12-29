defmodule Naive.Leader do
  @moduledoc """
  Starts the traders of a symbol and keeps the last state of each one, so that a trader
  that crashes goes on with the orders it had.

  It starts one trader. Each time a trader sees the price fall too much after its
  purchase, the leader starts one more, up to the `chunks` in the settings.
  """

  # When the leader finishes, `Naive.SymbolSupervisor` stops too.
  use GenServer, restart: :transient, significant: true

  alias Naive.Schema.Settings, as: SettingsSchema
  alias Naive.{Settings, SymbolSupervisor, Trader}

  require Logger

  @retry_interval_ms 5_000

  defmodule State do
    @moduledoc false

    @enforce_keys [:symbol]
    # `traders` maps the pid of each trader to its last state.
    defstruct [:symbol, :settings, :filters, traders: %{}]
  end

  def start_link(symbol) do
    GenServer.start_link(__MODULE__, symbol, name: Core.Registry.name(__MODULE__, symbol))
  end

  @doc "Keeps the new state of the trader that calls it."
  @spec trader_updated(Trader.State.t()) :: :ok
  def trader_updated(%Trader.State{symbol: symbol} = trader) do
    call(symbol, {:trader_updated, trader})
  end

  @doc "Asks for one more trader. The trader that calls it does not ask again."
  @spec rebuy(Trader.State.t()) :: :ok
  def rebuy(%Trader.State{symbol: symbol} = trader), do: call(symbol, {:rebuy, trader})

  @doc "Uses these settings for every purchase from now on."
  @spec update_settings(SettingsSchema.t()) :: :ok
  def update_settings(%SettingsSchema{symbol: symbol} = settings) do
    # Does not wait, because the leader may be waiting for the exchange.
    GenServer.cast(Core.Registry.name(__MODULE__, symbol), {:update_settings, settings})
  end

  @impl true
  def init(symbol), do: {:ok, %State{symbol: symbol}, {:continue, :start}}

  @impl true
  def handle_continue(:start, %State{} = state), do: start(state)

  @impl true
  def handle_call({:trader_updated, trader}, {pid, _tag}, %State{} = state) do
    {:reply, :ok, put_trader(state, pid, trader)}
  end

  def handle_call({:rebuy, trader}, {pid, _tag}, %State{} = state) do
    state = put_trader(state, pid, trader)

    cond do
      shutting_down?(state) ->
        Logger.info("No new trader for #{state.symbol}, because it is shutting down")
        {:reply, :ok, state}

      all_chunks_in_use?(state) ->
        Logger.info("#{state.symbol} already has all its traders")
        {:reply, :ok, state}

      true ->
        {:reply, :ok, start_trader(state)}
    end
  end

  @impl true
  def handle_cast({:update_settings, settings}, %State{} = state) do
    state = %{state | settings: settings}

    if shutting_down?(state) and state.traders == %{} do
      finish(state)
    else
      # Only those that did not buy yet stop. The ones that take their place, if any,
      # have the new settings.
      state.traders |> Map.keys() |> Enum.each(&Trader.stop_if_idle/1)
      {:noreply, state}
    end
  end

  @impl true
  def handle_info(:start, %State{traders: traders} = state) when traders == %{}, do: start(state)

  # It started before this retry, because somebody undid a shutdown.
  def handle_info(:start, %State{} = state), do: {:noreply, state}

  def handle_info({:DOWN, _ref, :process, pid, reason}, %State{} = state) do
    {trader, traders} = Map.pop!(state.traders, pid)
    state = %{state | traders: traders}

    cond do
      reason != :normal ->
        Logger.error("Trader #{trader.id} crashed. Starting it again with its orders")
        {:noreply, start_trader(state, Trader.recover(trader))}

      shutting_down?(state) and traders == %{} ->
        finish(state)

      # The chunks are still all in use when their number in the settings became lower.
      shutting_down?(state) or all_chunks_in_use?(state) ->
        {:noreply, state}

      true ->
        {:noreply, start_trader(state)}
    end
  end

  defp start(%State{symbol: symbol} = state) do
    with {:ok, settings} <- Settings.fetch(symbol),
         {:ok, filters} <- exchange().fetch_symbol_filters(symbol) do
      state = %{state | settings: settings, filters: filters}

      # After a crash the traders are gone, so there is nothing left to wait for.
      if shutting_down?(state), do: finish(state), else: {:noreply, start_trader(state)}
    else
      {:error, reason} ->
        Logger.error(
          "Trading of #{symbol} did not start: #{inspect(reason)}. " <>
            "Trying again in #{@retry_interval_ms} ms"
        )

        Process.send_after(self(), :start, @retry_interval_ms)
        {:noreply, state}
    end
  end

  defp finish(%State{symbol: symbol} = state) do
    case Settings.finish_shutdown(symbol) do
      :ok ->
        Logger.info("The last trade of #{symbol} finished. Stopping")
        {:stop, :normal, state}

      {:error, :started_again} ->
        start(state)
    end
  end

  defp start_trader(state), do: start_trader(state, new_trader(state))

  defp start_trader(%State{symbol: symbol, traders: traders} = state, trader) do
    {:ok, pid} = DynamicSupervisor.start_child(SymbolSupervisor.traders(symbol), {Trader, trader})
    Process.monitor(pid)

    %{state | traders: Map.put(traders, pid, trader)}
  end

  defp new_trader(%State{symbol: symbol, settings: settings, filters: filters}) do
    %Trader.State{
      id: Base.encode16(:crypto.strong_rand_bytes(8), case: :lower),
      symbol: symbol,
      budget: Decimal.div(settings.budget, settings.chunks),
      buy_down_interval: settings.buy_down_interval,
      profit_interval: settings.profit_interval,
      rebuy_interval: settings.rebuy_interval,
      tick_size: filters.tick_size,
      step_size: filters.step_size
    }
  end

  defp put_trader(%State{traders: traders} = state, pid, trader) do
    %{state | traders: Map.replace!(traders, pid, trader)}
  end

  defp shutting_down?(%State{settings: settings}), do: settings.status == :shutdown

  defp all_chunks_in_use?(%State{traders: traders, settings: settings}) do
    map_size(traders) >= settings.chunks
  end

  defp call(symbol, message) do
    GenServer.call(Core.Registry.name(__MODULE__, symbol), message)
  end

  defp exchange, do: Application.fetch_env!(:naive, :exchange)
end
