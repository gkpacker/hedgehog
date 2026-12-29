defmodule Core.Exchange.FeeTest do
  use ExUnit.Case, async: true

  alias Core.Exchange.Fee

  defp profit(quantity, buy_price, sell_price, fee) do
    [quantity, buy_price, sell_price, fee]
    |> Enum.map(&Decimal.new/1)
    |> then(&apply(Fee, :profit, &1))
  end

  test "profit/4 takes the fee from the purchase and from the sale" do
    # Pays 2 * 100.1 and gets 2 * 109.89.
    assert profit("2", "100", "110", "0.001") |> Decimal.equal?("19.58")
    # The price went up less than the two fees.
    assert profit("2", "100", "100.1", "0.001") |> Decimal.equal?("-0.2002")
  end
end
