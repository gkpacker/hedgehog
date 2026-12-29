defmodule Core.TradeEvent do
  @moduledoc """
  A trade that happened in the market, live or replayed from the warehouse.
  """

  @type t :: %__MODULE__{
          event_type: String.t(),
          event_time: integer,
          symbol: String.t(),
          trade_id: integer,
          price: Decimal.t(),
          quantity: Decimal.t(),
          trade_time: integer,
          buyer_market_maker: boolean
        }

  defstruct [
    :event_type,
    :event_time,
    :symbol,
    :trade_id,
    :price,
    :quantity,
    :trade_time,
    :buyer_market_maker
  ]
end
