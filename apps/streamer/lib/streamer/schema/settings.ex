defmodule Streamer.Schema.Settings do
  @moduledoc "Whether the bot receives the trades of a symbol."

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "settings" do
    field(:symbol, :string)
    field(:status, Ecto.Enum, values: [:on, :off])

    timestamps()
  end
end
