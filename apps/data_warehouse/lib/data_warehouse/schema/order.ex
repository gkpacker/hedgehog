defmodule DataWarehouse.Schema.Order do
  @moduledoc "The last known state of an order of the bot."

  use Ecto.Schema

  alias DataWarehouse.Schema.DecimalText

  @type t :: %__MODULE__{}

  @primary_key false

  schema "orders" do
    field(:symbol, :string, primary_key: true)
    field(:order_id, :integer, primary_key: true)
    field(:client_order_id, :string)
    field(:price, DecimalText)
    field(:original_quantity, DecimalText)
    field(:executed_quantity, DecimalText)
    field(:cummulative_quote_quantity, DecimalText)
    field(:status, :string)
    field(:time_in_force, :string)
    field(:type, :string)
    field(:side, :string)
    field(:time, :integer)
    field(:update_time, :integer)

    timestamps()
  end
end
