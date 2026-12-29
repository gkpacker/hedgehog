defmodule Core.Exchange.Fee do
  @moduledoc """
  What the exchange charges for each order, as a fraction of its value: `0.001` is 0.1%.
  """

  alias Decimal, as: D

  @doc """
  The fee of Binance for an account that pays it in BNB, as the bot needs. Without BNB it is
  0.1% and comes out of what was bought, so there is not enough left to sell.
  """
  @spec default() :: D.t()
  def default, do: D.new("0.00075")

  @doc "What is left of buying and selling this quantity, after the fees of the two orders."
  @spec profit(quantity :: D.t(), buy_price :: D.t(), sell_price :: D.t(), fee :: D.t()) :: D.t()
  def profit(quantity, buy_price, sell_price, fee) do
    paid = D.mult(buy_price, D.add(1, fee))
    received = D.mult(sell_price, D.sub(1, fee))

    D.mult(quantity, D.sub(received, paid))
  end
end
