defmodule Core.Exchange.Order do
  @moduledoc """
  An order of the bot, as the exchange last described it.

  The exchange chooses the `order_id`, which is unique only inside the symbol. The bot
  chooses the `client_order_id`: the two orders of a trade have the ids `<trade>-buy` and
  `<trade>-sell`.

  `side`, `status`, `type` and `time_in_force` keep the text that Binance uses, such as
  `"BUY"` and `"FILLED"`.
  """

  @type t :: %__MODULE__{
          order_id: integer,
          client_order_id: String.t(),
          symbol: String.t(),
          side: String.t(),
          type: String.t(),
          time_in_force: String.t(),
          status: String.t(),
          price: Decimal.t(),
          original_quantity: Decimal.t(),
          executed_quantity: Decimal.t(),
          cummulative_quote_quantity: Decimal.t() | nil,
          time: integer,
          update_time: integer
        }

  @enforce_keys [
    :order_id,
    :client_order_id,
    :symbol,
    :side,
    :status,
    :price,
    :original_quantity
  ]
  defstruct @enforce_keys ++
              [
                :type,
                :time_in_force,
                :executed_quantity,
                :cummulative_quote_quantity,
                :time,
                :update_time
              ]
end
