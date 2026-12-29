defmodule Core.Exchange do
  @moduledoc """
  What the bot needs from an exchange.

  `Core.Exchange.Binance` sends real orders and `BinanceMock` simulates them. The one
  in use is `config :naive, exchange: module`.

  Binance tells that an order was filled only in a private stream that the bot does
  not read. Whoever places an order must ask for it with `c:get_order/2` from time to
  time. An exchange that does know can also call `Core.PubSub.broadcast_filled/1`, so
  that nobody waits for the next question.

  Whoever places an order also chooses its `client_order_id`, which must be new and have
  up to 36 letters, digits, `-` or `_`. An error such as a timeout does not mean that
  the order was refused, and `c:get_order/2` tells whether it exists.
  """

  alias Core.Exchange.Order

  @typedoc """
  What the exchange accepts. Prices are multiples of `tick_size`, quantities are multiples of
  `step_size`, and the price times the quantity is at least `min_notional`.
  """
  @type filters :: %{
          tick_size: Decimal.t(),
          step_size: Decimal.t(),
          min_notional: Decimal.t()
        }

  @callback fetch_symbols() :: {:ok, [String.t()]} | {:error, term}

  @callback fetch_symbol_filters(symbol :: String.t()) :: {:ok, filters} | {:error, term}

  @callback order_limit_buy(
              symbol :: String.t(),
              quantity :: Decimal.t(),
              price :: Decimal.t(),
              client_order_id :: String.t()
            ) :: {:ok, Order.t()} | {:error, term}

  @callback order_limit_sell(
              symbol :: String.t(),
              quantity :: Decimal.t(),
              price :: Decimal.t(),
              client_order_id :: String.t()
            ) :: {:ok, Order.t()} | {:error, term}

  @callback get_order(symbol :: String.t(), client_order_id :: String.t()) ::
              {:ok, Order.t()} | {:error, :not_found | term}
end
