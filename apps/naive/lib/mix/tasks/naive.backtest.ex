defmodule Mix.Tasks.Naive.Backtest do
  @shortdoc "Shows what the bot would have earned in the past"

  @moduledoc """
  Shows what the bot would have earned in the past. It needs no database and no account.

      mix naive.backtest BTCBRL 2026-01 2026-11
      mix naive.backtest BTCBRL 2026-01 2026-11 --chunks 3 --profit-interval 0.01
      mix naive.backtest BTCBRL 2026-01 2026-11 --tune

  It downloads the prices of these months from Binance, which publishes each month in the
  first days of the next one. All the results are percentages of the budget, after the fees.
  `Naive.Backtest` explains them.

  ## Options

    * `--chunks`, `--budget`, `--buy-down-interval`, `--profit-interval` and
      `--rebuy-interval` replace the default settings, which are in `config/config.exs`.
      `Naive.Schema.Settings` explains them.
    * `--fee` is what Binance charges for each order. The default is `0.00075`, which is
      0.075%, for an account that pays the fees in BNB.
    * `--tune` tries hundreds of settings with this budget in the first two thirds of the
      months, and shows what the best ones did in the other months. `Naive.Tuning` explains
      why only the other months count.
  """

  use Mix.Task

  alias Core.Candles
  alias Core.Exchange.{Binance, Fee}
  alias Naive.{Backtest, Settings, Tuning}
  alias Naive.Backtest.Result

  @requirements ["app.config"]

  @options [
    chunks: :string,
    budget: :string,
    buy_down_interval: :string,
    profit_interval: :string,
    rebuy_interval: :string,
    fee: :float,
    tune: :boolean
  ]

  @best_count 5

  @impl true
  def run(args) do
    {options, args} = OptionParser.parse!(args, strict: @options)
    {fee, options} = Keyword.pop(options, :fee, Decimal.to_float(Fee.default()))
    {tune, changes} = Keyword.pop(options, :tune, false)
    {symbol, first, last} = parse_args(args)
    settings = settings(changes)

    # The databases stay off, but the downloads need this.
    {:ok, _apps} = Application.ensure_all_started(:httpoison)
    market = %{fee: Decimal.from_float(fee), filters: fetch_filters(symbol)}
    months = fetch_months(symbol, first, last)

    if tune,
      do: tune(symbol, first, months, settings, market),
      else: backtest(symbol, first, months, settings, market)
  end

  defp backtest(symbol, first, months, settings, market) do
    candles = Enum.concat(months)
    result = Backtest.run(candles, settings, market.filters, market.fee)
    percent = &percent(&1, settings)

    Mix.shell().info("""
    #{symbol}, #{period(first, months)}, in % of the budget after the fees:

    trades #{pad(result.trades)}
    earned #{percent.(result.earned)}  from the trades that finished
    unsold #{percent.(result.unsold)}  from selling the rest at the last price
    total  #{percent.(Result.total(result))}
    worst  #{percent.(result.worst)}  the lowest total on the way
    hold   #{percent.(hold(candles, settings, market))}  from buying at the first price and selling at the last one
    """)
  end

  defp tune(symbol, first, months, settings, market) do
    {first_months, later_months} = Enum.split(months, div(2 * length(months), 3))
    if first_months == [], do: Mix.raise("--tune needs at least two months")

    chosen_in = Enum.concat(first_months)
    checked_in = Enum.concat(later_months)
    later = Date.shift(first, month: length(first_months))
    tries = Tuning.run(chosen_in, checked_in, settings.budget, market.filters, market.fee)

    current = %{
      settings: settings,
      first: Backtest.run(chosen_in, settings, market.filters, market.fee),
      later: Backtest.run(checked_in, settings, market.filters, market.fee)
    }

    Mix.shell().info("""
    #{symbol}, in % of the budget after the fees. The best of #{length(tries)} settings in the
    first period, and what they did in the other one, which took no part in the choice:

                                        #{period(first, first_months)}  #{period(later, later_months)}
    chunks  buy_down  profit   rebuy       total     worst       total     worst
    #{tries |> Enum.take(@best_count) |> Enum.map_join("\n", &row/1)}

    #{row(current)}  (current)
    hold                             #{percent(hold(chosen_in, settings, market), settings)}            #{percent(hold(checked_in, settings, market), settings)}

    With a profit: #{count_profits(tries, :first)} settings in the first period and #{count_profits(tries, :later)} in the other one.
    """)
  end

  defp row(%{settings: settings, first: first, later: later}) do
    [
      String.pad_leading("#{settings.chunks}", 6),
      String.pad_leading("#{settings.buy_down_interval}", 10),
      String.pad_leading("#{settings.profit_interval}", 8),
      String.pad_leading("#{settings.rebuy_interval}", 8),
      "  ",
      percent(Result.total(first), settings),
      percent(first.worst, settings),
      "  ",
      percent(Result.total(later), settings),
      percent(later.worst, settings)
    ]
  end

  defp count_profits(tries, period) do
    Enum.count(tries, &(&1 |> Map.fetch!(period) |> Result.total() |> Decimal.positive?()))
  end

  defp hold(candles, settings, market), do: Backtest.hold(candles, settings.budget, market.fee)

  defp period(first, months) do
    last = Date.shift(first, month: length(months) - 1)
    Calendar.strftime(first, "%Y-%m to ") <> Calendar.strftime(last, "%Y-%m")
  end

  defp percent(amount, settings) do
    amount
    |> Decimal.div(settings.budget)
    |> Decimal.mult(100)
    |> Decimal.round(2)
    |> Decimal.to_string(:normal)
    |> pad()
  end

  defp pad(value), do: String.pad_leading("#{value}", 10)

  defp parse_args([symbol, first, last]) do
    with {:ok, first} <- Date.from_iso8601(first <> "-01"),
         {:ok, last} <- Date.from_iso8601(last <> "-01"),
         true <- Date.compare(first, last) != :gt do
      {String.upcase(symbol), first, last}
    else
      _error -> Mix.raise("Expected two months in order, such as 2026-01 2026-11")
    end
  end

  defp parse_args(_args) do
    Mix.raise("Expected a symbol and two months: mix naive.backtest BTCBRL 2026-01 2026-11")
  end

  defp settings(changes) do
    case Settings.customize_defaults(changes) do
      {:ok, settings} -> settings
      {:error, changeset} -> Mix.raise("Invalid settings: #{inspect(changeset.errors)}")
    end
  end

  defp fetch_filters(symbol) do
    case Binance.fetch_symbol_filters(symbol) do
      {:ok, filters} -> filters
      {:error, reason} -> Mix.raise("Could not get the rules of #{symbol}: #{inspect(reason)}")
    end
  end

  defp fetch_months(symbol, first, last) do
    case Candles.fetch(symbol, first, last) do
      {:ok, months} -> months
      {:error, {reason, url}} -> Mix.raise("Could not download #{url}: #{inspect(reason)}")
    end
  end
end
