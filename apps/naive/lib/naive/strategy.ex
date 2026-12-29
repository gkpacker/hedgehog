defmodule Naive.Strategy do
  @moduledoc """
  The prices and quantities of a trade. It only calculates: it knows no process and no
  exchange.
  """

  alias Decimal, as: D

  # The sale has to pay for the fees of the two orders. This is what Binance charges without
  # the discount of `Core.Exchange.Fee.default/0`.
  @price_with_fee D.new("1.001")

  @doc "A price `buy_down_interval` below the current one."
  @spec buy_price(D.t(), D.t(), D.t()) :: D.t()
  def buy_price(current_price, buy_down_interval, tick_size) do
    current_price
    |> D.sub(D.mult(current_price, buy_down_interval))
    |> round_down(tick_size)
  end

  @doc "How much the budget buys at this price."
  @spec quantity(D.t(), D.t(), D.t()) :: D.t()
  def quantity(budget, price, step_size) do
    budget |> D.div(price) |> round_down(step_size)
  end

  @doc """
  The lowest price that leaves `profit_interval` after the fees of the purchase and of the
  sale.

  It rounds up. In a cheap currency one tick can be worth more than the profit and the
  fees, so rounding down would sell at the price of the purchase, with a loss.
  """
  @spec sell_price(D.t(), D.t(), D.t()) :: D.t()
  def sell_price(buy_price, profit_interval, tick_size) do
    buy_price
    |> D.mult(@price_with_fee)
    |> D.mult(D.add(1, profit_interval))
    |> D.mult(@price_with_fee)
    |> round_up(tick_size)
  end

  @doc "Whether the price fell more than `rebuy_interval` since the purchase."
  @spec rebuy?(D.t(), D.t(), D.t()) :: boolean
  def rebuy?(current_price, buy_price, rebuy_interval) do
    D.lt?(current_price, rebuy_price(buy_price, rebuy_interval))
  end

  @doc "The price that is `rebuy_interval` below the purchase."
  @spec rebuy_price(D.t(), D.t()) :: D.t()
  def rebuy_price(buy_price, rebuy_interval) do
    D.sub(buy_price, D.mult(buy_price, rebuy_interval))
  end

  # The exchange only accepts multiples of its tick size and of its step size.
  defp round_down(number, step), do: number |> D.div_int(step) |> D.mult(step)

  defp round_up(number, step) do
    rounded = round_down(number, step)
    if D.lt?(rounded, number), do: D.add(rounded, step), else: rounded
  end
end
