defmodule Naive.TradingCase do
  @moduledoc """
  For the tests in which the bot trades.

  Each test has its own symbol. Its settings are two chunks of 1000 each, purchases 1%
  below the price, a profit of 2% and one more trader when the price falls 5%. So, with
  the price at 100, a trader:

    * buys 10.000 at 99.00;
    * sells them at 101.19, which is 99.00 plus the profit and two fees of 0.1%;
    * asks for one more trader when the price is below 94.05.

  The exchange is `BinanceMock`. To change one of its functions, use
  `Mox.stub(Naive.ExchangeMock, name, function)`.
  """

  use ExUnit.CaseTemplate

  import Ecto.Query, only: [from: 2]

  alias Core.Exchange.Order
  alias Core.{PubSub, TradeEvent}
  alias Ecto.Adapters.SQL.Sandbox
  alias Naive.{ExchangeMock, Leader, Repo, SymbolSupervisor}
  alias Naive.Schema.Settings

  @filters %{
    tick_size: Decimal.new("0.01"),
    step_size: Decimal.new("0.001"),
    min_notional: Decimal.new("10")
  }

  @settings %Settings{
    chunks: 2,
    budget: Decimal.new(2000),
    buy_down_interval: Decimal.new("0.01"),
    profit_interval: Decimal.new("0.02"),
    rebuy_interval: Decimal.new("0.05")
  }

  using do
    quote do
      import Mox, only: [stub: 3]
      import Naive.TradingCase

      alias Core.Exchange.Order
      alias Naive.ExchangeMock
    end
  end

  setup do
    owner = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> Sandbox.stop_owner(owner) end)

    Mox.set_mox_global()
    Mox.stub_with(ExchangeMock, BinanceMock)
    Mox.stub(ExchangeMock, :fetch_symbol_filters, fn _symbol -> {:ok, @filters} end)

    %{symbol: add_symbol()}
  end

  @doc "Adds a symbol, sends its orders to the test and stops it when the test ends."
  def add_symbol do
    symbol = "TEST#{System.unique_integer([:positive])}"

    Repo.insert!(%{@settings | symbol: symbol, status: :off})

    PubSub.subscribe(PubSub.topic(:orders, symbol))
    on_exit(fn -> if running?(symbol), do: Naive.stop_trading(symbol) end)

    symbol
  end

  def filters, do: @filters

  def settings, do: @settings

  def running?(symbol), do: Core.Registry.whereis(SymbolSupervisor, symbol) != nil

  def status(symbol), do: Repo.get_by!(Settings, symbol: symbol).status

  def change_settings(symbol, changes) do
    {1, nil} = Repo.update_all(from(s in Settings, where: s.symbol == ^symbol), set: changes)
    :ok
  end

  @doc "Starts to trade the symbol and returns its first trader."
  def start(symbol) do
    {:ok, _pid} = Naive.start_trading(symbol)
    new_trader(symbol, [])
  end

  @doc "Tells everyone about a trade in the market."
  def trade(symbol, price) do
    PubSub.broadcast(%TradeEvent{event_type: "trade", symbol: symbol, price: Decimal.new(price)})
  end

  @doc "Makes the traders do now what they do every few seconds."
  def check(symbol) do
    for trader <- traders(symbol) do
      # A trader that is still handling a check drops the ones that come in the meantime.
      :sys.get_state(trader)
      send(trader, :check)
    end
  end

  @doc "In how many milliseconds the trader asks about its order again."
  def next_check(trader), do: Process.read_timer(:sys.get_state(trader).check_timer)

  def traders(symbol) do
    for {_id, pid, _type, _modules} <- supervised_traders(symbol), is_pid(pid), do: pid
  end

  defp supervised_traders(symbol) do
    symbol |> SymbolSupervisor.traders() |> DynamicSupervisor.which_children()
  end

  @doc "Waits for a trader that is not one of these."
  def new_trader(symbol, known) do
    case traders(symbol) -- known do
      [trader] -> trader
      [] -> new_trader(symbol, known)
    end
  end

  @doc "Kills the trader and returns the one that the leader starts in its place."
  def crash(symbol, trader) do
    known = traders(symbol)
    Process.exit(trader, :kill)

    new_trader(symbol, known)
  end

  @doc "Waits until everyone handled the trades so far."
  def settle(symbol) do
    :sys.get_state(BinanceMock)
    symbol |> traders() |> Enum.each(&handle_messages/1)

    # The leader may still have to start the next trader in place of one that finished.
    leader = :sys.get_state(Core.Registry.whereis(Leader, symbol))

    if leader.traders |> Map.keys() |> Enum.all?(&Process.alive?/1),
      do: :ok,
      else: settle(symbol)
  end

  defp handle_messages(trader) do
    :sys.get_state(trader)
  catch
    # It finished its trade.
    :exit, _reason -> :ok
  end

  @doc "Waits for this order, and ignores the others that came before it."
  def assert_order(side, status, price, quantity) do
    price = Decimal.new(price)
    quantity = Decimal.new(quantity)

    assert_receive %Order{
                     side: ^side,
                     status: ^status,
                     price: ^price,
                     original_quantity: ^quantity
                   } = order

    order
  end

  @doc "Waits until nothing of the symbol is running."
  def assert_stops(symbol, action) do
    ref = SymbolSupervisor |> Core.Registry.whereis(symbol) |> Process.monitor()
    action.()
    assert_receive {:DOWN, ^ref, :process, _pid, _reason}
  end
end
