defmodule Naive.StrategyTest do
  use ExUnit.Case, async: true

  alias Naive.Strategy

  defp d(text), do: Decimal.new(text)

  test "buy_price/3 goes below the current price and rounds down to the tick" do
    assert Strategy.buy_price(d("100"), d("0.01"), d("0.01")) == d("99.00")
    # 48490.01 - 24.245005 = 48465.764995
    assert Strategy.buy_price(d("48490.01"), d("0.0005"), d("0.01")) == d("48465.76")
    assert Strategy.buy_price(d("48490.01"), d("0.0005"), d("5")) == d("48465")
    assert Strategy.buy_price(d("0.00001234"), d("0.01"), d("0.00000001")) == d("0.00001221")
  end

  test "quantity/3 never costs more than the budget and rounds down to the step" do
    assert Strategy.quantity(d("1000"), d("100"), d("0.001")) == d("10.000")
    assert Strategy.quantity(d("1000"), d("3"), d("0.01")) == d("333.33")
    assert Strategy.quantity(d("1000"), d("3"), d("1")) == d("333")
  end

  test "sell_price/3 leaves the profit after the fee of 0.1% of each order" do
    # 100 * 1.001 * 1.01 * 1.001 = 101.202101
    assert Strategy.sell_price(d("100"), d("0.01"), d("0.000001")) == d("101.202101")
    # Without a profit, it still pays the fees.
    assert Strategy.sell_price(d("100"), d("0"), d("0.0001")) == d("100.2001")
  end

  test "sell_price/3 rounds up to the tick, so that it never sells at a loss" do
    assert Strategy.sell_price(d("100"), d("0.01"), d("0.01")) == d("101.21")
    # One tick is 1.5% of this price. Rounding down would sell at 0.000068 too.
    assert Strategy.sell_price(d("0.000068"), d("0.0012"), d("0.000001")) == d("0.000069")
  end

  test "rebuy_price/2 is the interval below the purchase" do
    assert Strategy.rebuy_price(d("99"), d("0.05")) == d("94.05")
  end

  test "rebuy?/3 is true only after the price falls more than the interval" do
    refute Strategy.rebuy?(d("101"), d("100"), d("0.05"))
    refute Strategy.rebuy?(d("95"), d("100"), d("0.05"))
    assert Strategy.rebuy?(d("94.99"), d("100"), d("0.05"))
  end
end
