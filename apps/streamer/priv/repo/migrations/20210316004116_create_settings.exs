defmodule Streamer.Repo.Migrations.CreateSettings do
  use Ecto.Migration

  def change do
    execute("CREATE TYPE streaming_status AS ENUM ('on', 'off')", "DROP TYPE streaming_status")

    create table(:settings, primary_key: false) do
      add(:id, :uuid, primary_key: true)
      add(:symbol, :text, null: false)
      add(:status, :streaming_status, default: "off", null: false)

      timestamps()
    end

    create(unique_index(:settings, [:symbol]))
  end
end
