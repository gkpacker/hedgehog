defmodule DataWarehouse.Schema.DecimalText do
  @moduledoc """
  A number that the database keeps as text, with the digits that the exchange sent.
  """

  use Ecto.Type

  @impl true
  def type, do: :string

  @impl true
  def cast(value), do: Decimal.cast(value)

  @impl true
  def load(text), do: Decimal.cast(text)

  @impl true
  def dump(%Decimal{} = number), do: {:ok, Decimal.to_string(number, :normal)}
  def dump(_value), do: :error
end
