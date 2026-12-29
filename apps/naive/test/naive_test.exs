defmodule NaiveTest do
  use Naive.TradingCase

  describe "start_trading/1" do
    test "buys below the price, sells with a profit and starts again", %{symbol: symbol} do
      trader = start(symbol)

      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "10.000")

      trade(symbol, "98.99")
      assert_order("BUY", "FILLED", "99.00", "10.000")
      assert_order("SELL", "NEW", "101.19", "10.000")

      trade(symbol, "101.20")
      assert_order("SELL", "FILLED", "101.19", "10.000")

      new_trader(symbol, [trader])
      trade(symbol, "102")
      assert_order("BUY", "NEW", "100.98", "9.803")
      assert status(symbol) == :on
    end

    test "accepts the symbol in lower case", %{symbol: symbol} do
      assert {:ok, _pid} = symbol |> String.downcase() |> Naive.start_trading()
      assert new_trader(symbol, [])
    end

    test "refuses a symbol that has no settings" do
      assert Naive.start_trading("NOPE") == {:error, :not_found}
    end

    test "changes the settings of the next purchase when it is already trading",
         %{symbol: symbol} do
      trader = start(symbol)
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "10.000")

      change_settings(symbol, budget: Decimal.new(4000))
      assert {:ok, _pid} = Naive.start_trading(symbol)

      trade(symbol, "98.99")
      assert_order("SELL", "NEW", "101.19", "10.000")
      trade(symbol, "101.20")
      new_trader(symbol, [trader])
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "20.000")
    end

    test "changes the settings of a trader that did not buy yet", %{symbol: symbol} do
      trader = start(symbol)

      change_settings(symbol, budget: Decimal.new(4000))
      Naive.start_trading(symbol)

      new_trader(symbol, [trader])
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "20.000")
    end
  end

  describe "update_settings/2" do
    test "changes the next purchase of a symbol that is trading", %{symbol: symbol} do
      trader = start(symbol)

      assert {:ok, %{status: :on}} = Naive.update_settings(symbol, budget: 4000)

      new_trader(symbol, [trader])
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "20.000")
    end

    test "does not start a symbol that is off", %{symbol: symbol} do
      assert {:ok, %{status: :off}} =
               symbol |> String.downcase() |> Naive.update_settings(budget: 4000)

      refute running?(symbol)
    end

    test "changes nothing when a setting is wrong", %{symbol: symbol} do
      start(symbol)

      assert {:error, %Ecto.Changeset{}} = Naive.update_settings(symbol, budget: -1)

      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "10.000")
    end
  end

  describe "the chunks" do
    test "each trader asks once for one more when the price falls after its purchase",
         %{symbol: symbol} do
      change_settings(symbol, chunks: 3, budget: Decimal.new(3000))
      first = start(symbol)
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "10.000")

      trade(symbol, "94.05")
      settle(symbol)
      assert traders(symbol) == [first]

      trade(symbol, "94.04")
      second = new_trader(symbol, [first])
      trade(symbol, "94.04")
      assert_order("BUY", "NEW", "93.09", "10.633")
      settle(symbol)
      assert Enum.sort(traders(symbol)) == Enum.sort([first, second])

      trade(symbol, "88.40")
      third = new_trader(symbol, [first, second])
      trade(symbol, "88.40")
      assert_order("BUY", "NEW", "87.51", "11.312")

      # The third one asks too, but the settings have three chunks.
      trade(symbol, "80")
      settle(symbol)
      assert Enum.sort(traders(symbol)) == Enum.sort([first, second, third])
    end

    test "are not exceeded after their number becomes lower", %{symbol: symbol} do
      first = start(symbol)
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "10.000")
      trade(symbol, "94")
      second = new_trader(symbol, [first])
      trade(symbol, "94")
      assert_order("BUY", "NEW", "93.06", "10.638")

      change_settings(symbol, chunks: 1)
      Naive.start_trading(symbol)

      # The second trader asks for one more.
      trade(symbol, "88")
      assert_order("SELL", "NEW", "95.12", "10.638")
      settle(symbol)
      assert Enum.sort(traders(symbol)) == Enum.sort([first, second])

      # It finishes and nobody takes its place, because the first one is still there.
      ref = Process.monitor(second)
      trade(symbol, "95.13")
      assert_receive {:DOWN, ^ref, :process, ^second, :normal}
      settle(symbol)
      assert traders(symbol) -- [second] == [first]

      # The first one finishes and the next one has the whole budget.
      trade(symbol, "101.20")
      new_trader(symbol, [first, second])
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "20.000")
    end
  end

  describe "shutdown_trading/1" do
    test "finishes the trade that is open and then turns the symbol off", %{symbol: symbol} do
      start(symbol)
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "10.000")

      assert {:ok, %{status: :shutdown}} = Naive.shutdown_trading(symbol)

      trade(symbol, "98.99")
      assert_order("SELL", "NEW", "101.19", "10.000")
      assert_stops(symbol, fn -> trade(symbol, "101.20") end)
      assert_order("SELL", "FILLED", "101.19", "10.000")
      assert status(symbol) == :off
    end

    test "buys nothing when there is no trade open", %{symbol: symbol} do
      start(symbol)

      assert_stops(symbol, fn -> Naive.shutdown_trading(symbol) end)
      assert status(symbol) == :off
    end

    test "does not add traders", %{symbol: symbol} do
      trader = start(symbol)
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "10.000")
      Naive.shutdown_trading(symbol)

      trade(symbol, "94")
      assert_order("SELL", "NEW", "101.19", "10.000")
      settle(symbol)
      assert traders(symbol) == [trader]
    end

    test "is undone by start_trading/1", %{symbol: symbol} do
      trader = start(symbol)
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "10.000")
      Naive.shutdown_trading(symbol)

      Naive.start_trading(symbol)

      trade(symbol, "98.99")
      assert_order("SELL", "NEW", "101.19", "10.000")
      trade(symbol, "101.20")
      new_trader(symbol, [trader])
      assert status(symbol) == :on
    end

    test "turns off a symbol that is not trading", %{symbol: symbol} do
      assert {:ok, %{status: :off}} = Naive.shutdown_trading(symbol)
      assert Naive.shutdown_trading("NOPE") == {:error, :not_found}
    end
  end

  describe "stop_trading/1" do
    test "stops at once", %{symbol: symbol} do
      start(symbol)
      trade(symbol, "100")
      assert_order("BUY", "NEW", "99.00", "10.000")

      assert {:ok, %{status: :off}} = Naive.stop_trading(symbol)
      refute running?(symbol)
    end

    test "refuses a symbol that has no settings" do
      assert Naive.stop_trading("NOPE") == {:error, :not_found}
    end
  end
end
