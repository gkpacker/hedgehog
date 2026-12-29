defmodule Mix.Tasks.Naive.BacktestTest do
  use ExUnit.Case, async: false

  alias Core.FakeBinance
  alias Mix.Tasks.Naive.Backtest

  @rules ~s({
    "timezone": "UTC", "serverTime": 0, "rateLimits": [], "exchangeFilters": [],
    "symbols": [{"symbol": "BTCBRL", "filters": [
      {"filterType": "PRICE_FILTER", "tickSize": "0.01"},
      {"filterType": "LOT_SIZE", "stepSize": "0.001"},
      {"filterType": "NOTIONAL", "minNotional": "10"}
    ]}]
  })

  # With the settings below it buys 10.000 at 99.00 and sells them at 101.19.
  @month """
  0,100.00000000,100.00000000,98.99000000,99.00000000,1
  1,99.00000000,101.20000000,99.00000000,101.00000000,1
  """

  @settings ~w(--chunks 1 --budget 1000 --buy-down-interval 0.01 --profit-interval 0.02 --fee 0.001)

  setup do
    shell = Mix.shell()
    Mix.shell(Mix.Shell.Process)
    on_exit(fn -> Mix.shell(shell) end)

    {:ok, {_name, zip}} = :zip.create(~c"month.zip", [{~c"month.csv", @month}], [:memory])

    FakeBinance.answer_with(fn
      "/api/v3/exchangeInfo" -> {200, @rules}
      "/data/" <> file -> if file =~ "2026-12", do: {404, ""}, else: {200, zip}
    end)
  end

  defp run(args) do
    Backtest.run(args)
    assert_received {:mix_shell, :info, [output]}

    output
  end

  test "shows the result of the months in % of the budget" do
    output = run(["btcbrl", "2026-01", "2026-01" | @settings])

    assert output =~ "BTCBRL, 2026-01 to 2026-01"
    assert output =~ ~r/trades +1$/m
    # 10 * (101.19 * 0.999 - 99 * 1.001) = 19.8981
    assert output =~ ~r/earned +1\.99 /
    assert output =~ ~r/unsold +0\.00 /
    assert output =~ ~r/total +1\.99$/m
    # 10 * (98.99 * 0.999 - 99 * 1.001) = -2.0799
    assert output =~ ~r/worst +-0\.21 /
    # 1000 / 100.1 * (101 * 0.999 - 100.1) = 7.98
    assert output =~ ~r/hold +0\.80 /
  end

  test "--tune chooses in the first two thirds of the months and checks in the others" do
    output = run(["BTCBRL", "2026-01", "2026-03", "--tune" | @settings])

    assert output =~ "2026-01 to 2026-02  2026-03 to 2026-03"
    # It trades twice in the first period and once in the other one.
    assert output =~ ~r/3\.98 +-0\.21 +1\.99 +-0\.21 +\(current\)/
  end

  test "explains what is wrong with the arguments" do
    for {args, message} <- [
          {["BTCBRL"], "a symbol and two months"},
          {["BTCBRL", "2026-13", "2026-13"], "two months in order"},
          {["BTCBRL", "2026-02", "2026-01"], "two months in order"},
          {["BTCBRL", "2026-01", "2026-01", "--budget", "0"], "budget"},
          {["BTCBRL", "2026-01", "2026-01", "--tune"], "two months"},
          {["BTCBRL", "2026-11", "2026-12"], "BTCBRL-1m-2026-12.zip"}
        ] do
      assert_raise Mix.Error, ~r/#{message}/, fn -> Backtest.run(args) end
    end
  end
end
