defmodule BinanceMock do
  @moduledoc """
  A simulated exchange. It accepts every order and fills it when the market trades at
  a better price, so the bot can run on real prices without real money.
  """

  @behaviour Core.Exchange

  use GenServer

  alias BinanceMock.OrderBook
  alias Core.Exchange.Order
  alias Core.{PubSub, TradeEvent}

  defmodule State do
    @moduledoc false

    @enforce_keys [:next_order_id]
    defstruct [:next_order_id, order_books: %{}]
  end

  def start_link(_opts), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  @impl Core.Exchange
  defdelegate fetch_symbols, to: Core.Exchange.Binance

  @impl Core.Exchange
  defdelegate fetch_symbol_filters(symbol), to: Core.Exchange.Binance

  @impl Core.Exchange
  def order_limit_buy(symbol, quantity, price, client_order_id) do
    GenServer.call(__MODULE__, {:place_order, "BUY", symbol, quantity, price, client_order_id})
  end

  @impl Core.Exchange
  def order_limit_sell(symbol, quantity, price, client_order_id) do
    GenServer.call(__MODULE__, {:place_order, "SELL", symbol, quantity, price, client_order_id})
  end

  @impl Core.Exchange
  def get_order(symbol, client_order_id) do
    GenServer.call(__MODULE__, {:get_order, symbol, client_order_id})
  end

  @impl GenServer
  def init(nil) do
    # The warehouse stores orders by id, so an id must not repeat after a restart.
    {:ok, %State{next_order_id: System.system_time(:millisecond)}}
  end

  @impl GenServer
  def handle_call({:place_order, side, symbol, quantity, price, client_id}, _from, state) do
    now = System.system_time(:millisecond)

    order = %Order{
      order_id: state.next_order_id,
      client_order_id: client_id,
      symbol: symbol,
      side: side,
      type: "LIMIT",
      time_in_force: "GTC",
      status: "NEW",
      price: price,
      original_quantity: quantity,
      executed_quantity: Decimal.new(0),
      cummulative_quote_quantity: Decimal.new(0),
      time: now,
      update_time: now
    }

    book = state.order_books |> fetch_or_open_book(symbol) |> OrderBook.add(order)

    state = %{
      state
      | next_order_id: state.next_order_id + 1,
        order_books: Map.put(state.order_books, symbol, book)
    }

    {:reply, {:ok, order}, state}
  end

  def handle_call({:get_order, symbol, client_id}, _from, state) do
    book = Map.get(state.order_books, symbol, %OrderBook{})

    {:reply, OrderBook.fetch(book, client_id), state}
  end

  @impl GenServer
  def handle_info(%TradeEvent{symbol: symbol, price: price}, %State{} = state) do
    book = Map.fetch!(state.order_books, symbol)
    {filled, book} = OrderBook.fill(book, price, System.system_time(:millisecond))
    Enum.each(filled, &PubSub.broadcast_filled/1)

    {:noreply, %{state | order_books: Map.put(state.order_books, symbol, book)}}
  end

  # The first order of a symbol is what makes its prices matter.
  defp fetch_or_open_book(order_books, symbol) do
    case order_books do
      %{^symbol => book} ->
        book

      %{} ->
        PubSub.subscribe(PubSub.topic(:trade_events, symbol))
        %OrderBook{}
    end
  end
end
