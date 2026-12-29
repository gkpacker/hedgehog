defmodule Naive.Schema.Settings do
  @moduledoc """
  How the bot trades a symbol.

  `budget` is in the currency of the prices, such as USDT in BTCUSDT, and is split
  between `chunks` traders. The intervals are fractions of a price: `0.0005` is 0.05%.
  With `status: :shutdown` the bot finishes the current trades and starts no other.
  """

  use Ecto.Schema

  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @intervals [:buy_down_interval, :profit_interval, :rebuy_interval]
  @tunable [:chunks, :budget | @intervals]

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "settings" do
    field(:symbol, :string)
    field(:chunks, :integer)
    field(:budget, :decimal)
    field(:buy_down_interval, :decimal)
    field(:profit_interval, :decimal)
    field(:rebuy_interval, :decimal)
    field(:status, Ecto.Enum, values: [:on, :off, :shutdown])

    timestamps()
  end

  @doc "Changes how the symbol trades. Raises when a name is not one of these settings."
  @spec changeset(t, keyword) :: Ecto.Changeset.t()
  def changeset(settings, changes) do
    changes = changes |> Keyword.validate!(@tunable) |> Map.new()

    changeset =
      settings
      |> cast(changes, @tunable)
      |> validate_required(@tunable)
      |> validate_number(:chunks, greater_than: 0)
      |> validate_number(:budget, greater_than: 0)

    # Whoever writes 1 wants 1%, and 1 is 100%.
    Enum.reduce(@intervals, changeset, fn interval, changeset ->
      validate_number(changeset, interval, greater_than_or_equal_to: 0, less_than: 1)
    end)
  end
end
