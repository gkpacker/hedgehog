defmodule Streamer.Binance do
  @moduledoc """
  Receives the trades of one symbol from Binance and broadcasts them.

  Losing the connection is routine, because Binance closes each one after 24 hours.
  The process then connects again, and waits longer after each failed attempt.
  """

  use WebSockex

  alias Core.{PubSub, TradeEvent}

  require Logger

  # Binance pings every 20 seconds, so after a quiet minute the connection is dead,
  # even if the network did not say so.
  @silence_limit_ms 60_000
  @max_delay_ms 30_000

  defmodule State do
    @moduledoc false

    @enforce_keys [:symbol]
    defstruct [:symbol, heard: true]
  end

  def start_link(symbol) do
    endpoint = Application.fetch_env!(:streamer, :stream_endpoint)
    url = "#{endpoint}/#{String.downcase(symbol)}@trade"

    result =
      WebSockex.start_link(url, __MODULE__, %State{symbol: symbol},
        name: Core.Registry.name(__MODULE__, symbol),
        # Without both options a failed first connection would stop the process.
        async: true,
        handle_initial_conn_failure: true
      )

    with {:ok, pid} <- result do
      schedule_silence_check(pid)
      {:ok, pid}
    end
  end

  @impl true
  def handle_connect(_conn, %State{symbol: symbol} = state) do
    Logger.info("Receiving the trades of #{symbol}")

    {:ok, %{state | heard: true}}
  end

  @impl true
  def handle_disconnect(%{reason: reason, attempt_number: attempt}, %State{} = state) do
    delay = delay_ms(attempt)

    Logger.warning(
      "No connection for the trades of #{state.symbol}: #{inspect(reason)}. " <>
        "Connecting again in #{delay} ms"
    )

    Process.sleep(delay)

    {:reconnect, state}
  end

  @impl true
  def handle_frame({:text, message}, %State{} = state) do
    case JSON.decode(message) do
      {:ok, %{"e" => "trade"} = trade} -> trade |> to_trade_event() |> PubSub.broadcast()
      {:ok, _other} -> Logger.info("Binance sent for #{state.symbol}: #{message}")
      {:error, _reason} -> Logger.error("Binance sent text that is not JSON: #{message}")
    end

    {:ok, %{state | heard: true}}
  end

  @impl true
  def handle_ping(ping, %State{} = state) do
    super(ping, %{state | heard: true})
  end

  @impl true
  def handle_info(:check_silence, %State{heard: heard} = state) do
    schedule_silence_check(self())

    if heard, do: {:ok, %{state | heard: false}}, else: {:close, state}
  end

  # https://developers.binance.com/docs/binance-spot-api-docs/web-socket-streams#trade-streams
  defp to_trade_event(trade) do
    %TradeEvent{
      event_type: trade["e"],
      event_time: trade["E"],
      symbol: trade["s"],
      trade_id: trade["t"],
      price: Decimal.new(trade["p"]),
      quantity: Decimal.new(trade["q"]),
      trade_time: trade["T"],
      buyer_market_maker: trade["m"]
    }
  end

  defp schedule_silence_check(pid) do
    Process.send_after(pid, :check_silence, @silence_limit_ms)
  end

  # 1, 2, 4, 8 and 16 seconds, and then the maximum.
  defp delay_ms(attempt) when attempt <= 5, do: 1_000 * 2 ** (attempt - 1)
  defp delay_ms(_attempt), do: @max_delay_ms
end
