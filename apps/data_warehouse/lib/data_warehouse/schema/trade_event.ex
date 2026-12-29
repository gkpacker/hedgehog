defmodule DataWarehouse.Schema.TradeEvent do
  @moduledoc """
  A trade that happened in the market.

  The table also has `buyer_order_id` and `seller_order_id`, with data from before June
  2024, when Binance stopped sending them.
  """

  use Ecto.Schema

  alias DataWarehouse.Schema.DecimalText

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "trade_events" do
    field(:event_type, :string)
    field(:event_time, :integer)
    field(:symbol, :string)
    field(:trade_id, :integer)
    field(:price, DecimalText)
    field(:quantity, DecimalText)
    field(:trade_time, :integer)
    field(:buyer_market_maker, :boolean)

    timestamps()
  end
end
