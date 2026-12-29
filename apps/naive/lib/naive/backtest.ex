defmodule Naive.Backtest do
  @moduledoc """
  Trades the prices of the past with some settings, to see what they would have earned.

  It has the rules of `Naive.Leader` and `Naive.Trader` without their processes, so a year
  takes less than a second. It assumes that:

    * An order is filled when the price goes past it, as in `BinanceMock`. A sale is never
      filled in the minute of its purchase, because a candle does not tell whether its
      highest price came before or after the lowest one.
    * The fees are paid in BNB, so all that was bought can be sold.
  """

  alias Core.Candles
  alias Core.Exchange.Fee
  alias Decimal, as: D
  alias Naive.Schema.Settings
  alias Naive.Strategy

  defmodule Trader do
    @moduledoc false

    # The prices are integers, as in `Core.Candles`.
    @enforce_keys [:quantity, :buy_price, :sell_price, :rebuy_price]
    defstruct @enforce_keys ++ [bought: false, asked: false]
  end

  defmodule Result do
    @moduledoc """
    What the settings earned, after the fees, in the currency of the prices.

      * `trades` is how many trades finished and `earned` is the profit of them.
      * `unsold` is what selling the rest at the last price would add. It is almost always
        a loss, because the bot only sells with a profit.
      * `worst` is the lowest that both together were.
    """

    @type t :: %__MODULE__{
            trades: non_neg_integer,
            earned: Decimal.t(),
            unsold: Decimal.t(),
            worst: Decimal.t()
          }

    defstruct trades: 0, earned: Decimal.new(0), unsold: Decimal.new(0), worst: Decimal.new(0)

    @spec total(t) :: Decimal.t()
    def total(%__MODULE__{earned: earned, unsold: unsold}), do: Decimal.add(earned, unsold)
  end

  @doc "`Core.Exchange.Fee` explains the `fee`."
  @spec run([Candles.candle(), ...], Settings.t(), Core.Exchange.filters(), D.t()) :: Result.t()
  def run([{open, _high, _low, _close} | _] = candles, settings, filters, fee) do
    market = %{
      settings: settings,
      budget: D.div(settings.budget, settings.chunks),
      filters: filters,
      fee: fee
    }

    trade(candles, limits([nil]), open, open, {[nil], %Result{}}, market)
  end

  @doc "The profit of buying with the whole budget at the first price and selling at the last one."
  @spec hold([Candles.candle(), ...], D.t(), D.t()) :: D.t()
  def hold([{open, _high, _low, _close} | _] = candles, budget, fee) do
    {_open, _high, _low, close} = List.last(candles)
    quantity = D.div(budget, D.mult(Candles.to_decimal(open), D.add(1, fee)))

    profit(quantity, open, close, fee)
  end

  # `traders` has a `nil` for each one that will buy at the next price. `lowest` is the
  # lowest price since the last candle that changed something, and `last` is the last price.
  defp trade(
         [{_open, high, low, close} | candles],
         {below, above} = limits,
         lowest,
         _last,
         state,
         market
       )
       when low >= below and high <= above,
       do: trade(candles, limits, min(lowest, low), close, state, market)

  defp trade([candle | candles], _limits, lowest, _last, {traders, result}, market) do
    {open, high, low, close} = candle

    result = update_worst(result, traders, min(lowest, low), market)
    traders = Enum.map(traders, &(&1 || place_purchase(open, market)))
    {traders, result} = Enum.map_reduce(traders, result, &fill(&1, &2, high, low, market))
    traders = add_traders(traders, low, market.settings.chunks)

    trade(candles, limits(traders), low, close, {traders, result}, market)
  end

  defp trade([], _limits, lowest, last, {traders, result}, market) do
    result = update_worst(result, traders, lowest, market)

    %{result | unsold: unsold(traders, last, market)}
  end

  # Nothing changes while the prices are between these two.
  defp limits(traders) do
    if nil in traders do
      {0, 0}
    else
      below = traders |> Enum.map(&next_below/1) |> Enum.max()
      sales = for %Trader{bought: true, sell_price: price} <- traders, do: price

      {below, Enum.min(sales, fn -> :infinity end)}
    end
  end

  defp next_below(%Trader{bought: false, buy_price: price}), do: price
  defp next_below(%Trader{asked: false, rebuy_price: price}), do: price
  defp next_below(%Trader{}), do: 0

  defp place_purchase(price, %{settings: settings, filters: filters} = market) do
    price = Candles.to_decimal(price)
    quantity = Strategy.quantity(market.budget, price, filters.step_size)
    buy_price = Strategy.buy_price(price, settings.buy_down_interval, filters.tick_size)
    sell_price = Strategy.sell_price(buy_price, settings.profit_interval, filters.tick_size)
    rebuy_price = Strategy.rebuy_price(buy_price, settings.rebuy_interval)

    # The exchange refuses the order, and the bot tries again.
    if D.lt?(D.mult(quantity, buy_price), filters.min_notional) do
      nil
    else
      %Trader{
        quantity: quantity,
        buy_price: Candles.from_decimal(buy_price),
        sell_price: Candles.from_decimal(sell_price),
        rebuy_price: Candles.from_decimal(rebuy_price)
      }
    end
  end

  defp fill(%Trader{bought: true, sell_price: price} = trader, result, high, _low, market)
       when high > price do
    profit = profit(trader.quantity, trader.buy_price, price, market.fee)

    {nil, %{result | trades: result.trades + 1, earned: D.add(result.earned, profit)}}
  end

  defp fill(%Trader{bought: false, buy_price: price} = trader, result, _high, low, _market)
       when low < price,
       do: {%{trader | bought: true}, result}

  defp fill(trader, result, _high, _low, _market), do: {trader, result}

  # Each trader asks once for one more.
  defp add_traders(traders, low, chunks) do
    {traders, asked} =
      Enum.map_reduce(traders, 0, fn
        %Trader{asked: false, rebuy_price: price} = trader, asked when low < price ->
          {%{trader | asked: true}, asked + 1}

        trader, asked ->
          {trader, asked}
      end)

    traders ++ List.duplicate(nil, min(asked, chunks - length(traders)))
  end

  defp update_worst(result, traders, price, market) do
    now = D.add(result.earned, unsold(traders, price, market))

    %{result | worst: D.min(result.worst, now)}
  end

  defp unsold(traders, price, market) do
    for %Trader{bought: true} = trader <- traders, reduce: D.new(0) do
      sum -> D.add(sum, profit(trader.quantity, trader.buy_price, price, market.fee))
    end
  end

  defp profit(quantity, buy_price, sell_price, fee) do
    Fee.profit(quantity, Candles.to_decimal(buy_price), Candles.to_decimal(sell_price), fee)
  end
end
