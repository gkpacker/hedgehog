defmodule Naive.LeaderTest do
  use Naive.TradingCase

  alias Naive.{DynamicSymbolSupervisor, Leader, Settings, SymbolSupervisor}

  # The symbols that are left after the supervisor of all of them handled this death.
  defp symbols_left(dead) do
    children = DynamicSupervisor.which_children(DynamicSymbolSupervisor.Workers)
    left = for {_id, pid, _type, _modules} <- children, do: pid

    if dead in left, do: symbols_left(dead), else: left
  end

  describe "when a trader crashes" do
    test "it goes on with its own orders", %{symbol: symbol} do
      first = start(symbol)
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "10.000")
      trade(symbol, "94")
      assert_order("SELL", "NEW", "101.19", "10.000")
      second = new_trader(symbol, [first])
      trade(symbol, "94")
      assert_order("BUY", "NEW", "93.06", "10.638")

      crash(symbol, second)
      crash(symbol, first)

      trade(symbol, "93.05")
      assert_order("BUY", "FILLED", "93.06", "10.638")
      assert_order("SELL", "NEW", "95.12", "10.638")
      trade(symbol, "101.20")
      assert_order("SELL", "FILLED", "95.12", "10.638")
      assert_order("SELL", "FILLED", "101.19", "10.000")
    end

    test "it finds the purchase that it could not tell about", %{symbol: symbol} do
      test = self()

      stub(ExchangeMock, :order_limit_buy, fn symbol, quantity, price, id ->
        {:ok, _order} = BinanceMock.order_limit_buy(symbol, quantity, price, id)
        send(test, {:placed, id})
        exit(:crash)
      end)

      trader = start(symbol)
      trade(symbol, "100")
      assert_receive {:placed, id}
      recovered = new_trader(symbol, [trader])
      assert next_check(recovered) > 20_000
      trade(symbol, "100")
      check(symbol)

      assert %Order{client_order_id: ^id} = assert_order("BUY", "NEW", "99.00", "10.000")
      refute_received {:placed, _id}
    end

    test "it finishes a shutdown", %{symbol: symbol} do
      trader = start(symbol)
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "10.000")
      Naive.shutdown_trading(symbol)

      crash(symbol, trader)

      trade(symbol, "98.99")
      assert_order("SELL", "NEW", "101.19", "10.000")
      assert_stops(symbol, fn -> trade(symbol, "101.20") end)
      assert status(symbol) == :off
    end
  end

  test "a crash of the leader during a shutdown does not make the bot buy again",
       %{symbol: symbol} do
    start(symbol)
    trade(symbol, "100")
    assert_order("BUY", "NEW", "99.00", "10.000")
    Naive.shutdown_trading(symbol)

    assert_stops(symbol, fn ->
      Leader |> Core.Registry.whereis(symbol) |> Process.exit(:kill)
    end)

    assert status(symbol) == :off
  end

  # `start_trading/1` changes the status first and tells the leader after that.
  test "goes on when the symbol is started again as its shutdown finishes", %{symbol: symbol} do
    trader = start(symbol)
    trade(symbol, "100")
    assert_order("BUY", "NEW", "99.00", "10.000")
    Naive.shutdown_trading(symbol)
    trade(symbol, "98.99")
    assert_order("SELL", "NEW", "101.19", "10.000")

    Settings.start(symbol)
    trade(symbol, "101.20")

    new_trader(symbol, [trader])
    trade(symbol, "100")
    assert_order("BUY", "NEW", "99.00", "10.000")
    assert status(symbol) == :on
  end

  test "a shutdown that is undone while the exchange does not answer leaves one trader",
       %{symbol: symbol} do
    test = self()

    stub(ExchangeMock, :fetch_symbol_filters, fn _symbol ->
      send(test, {:asked, self()})
      receive do: ({:answer, answer} -> answer)
    end)

    {:ok, _pid} = Naive.start_trading(symbol)
    assert_receive {:asked, leader}
    Naive.shutdown_trading(symbol)
    Naive.start_trading(symbol)

    send(leader, {:answer, {:error, {:http_error, :timeout}}})
    assert_receive {:asked, ^leader}
    send(leader, {:answer, {:ok, filters()}})
    # What it does some time after the first answer.
    send(leader, :start)

    assert map_size(:sys.get_state(leader).traders) == 1
    refute_received {:asked, _leader}
  end

  test "a symbol that keeps crashing stops alone", %{symbol: symbol} do
    faulty = add_symbol()

    stub(ExchangeMock, :fetch_symbol_filters, fn
      ^faulty -> raise "no filters for a symbol that left the exchange"
      _symbol -> {:ok, filters()}
    end)

    start(symbol)
    healthy_supervisor = Core.Registry.whereis(SymbolSupervisor, symbol)

    {:ok, supervisor} = Naive.start_trading(faulty)
    ref = Process.monitor(supervisor)
    assert_receive {:DOWN, ^ref, :process, ^supervisor, _reason}

    # Starting it again until its supervisor gives up would stop all the symbols.
    assert symbols_left(supervisor) == [healthy_supervisor]
    trade(symbol, "100")
    assert_order("BUY", "NEW", "99.00", "10.000")
  end

  # The other tests ask for the next check. This one proves that every check comes without
  # help, so it waits for two of them, of 5 seconds.
  test "asks the exchange again by itself", %{symbol: symbol} do
    unavailable = add_symbol()
    {:ok, answers} = Agent.start_link(fn -> [{:error, {:http_error, :timeout}}] end)

    stub(ExchangeMock, :fetch_symbol_filters, fn
      ^unavailable ->
        Agent.get_and_update(answers, fn
          [error] -> {error, []}
          [] -> {{:ok, filters()}, []}
        end)

      _symbol ->
        {:ok, filters()}
    end)

    stub(ExchangeMock, :get_order, fn symbol, id ->
      {:ok, order} = BinanceMock.get_order(symbol, id)
      {:ok, %{order | status: "FILLED"}}
    end)

    {:ok, _pid} = Naive.start_trading(unavailable)
    start(symbol)
    trade(symbol, "100")

    assert_receive %Order{symbol: ^symbol, side: "SELL", status: "NEW"}, 6_000
    new_trader(unavailable, [])
    trade(unavailable, "100")
    assert_receive %Order{symbol: ^unavailable, side: "BUY"}
    assert_receive %Order{symbol: ^symbol, side: "SELL", status: "FILLED"}, 6_000
  end
end
