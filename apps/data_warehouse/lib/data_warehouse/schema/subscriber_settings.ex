defmodule DataWarehouse.Schema.SubscriberSettings do
  @moduledoc "Whether the bot stores the messages of a topic."

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}

  schema "subscriber_settings" do
    field(:topic, :string)
    field(:status, Ecto.Enum, values: [:on, :off])

    timestamps()
  end
end
