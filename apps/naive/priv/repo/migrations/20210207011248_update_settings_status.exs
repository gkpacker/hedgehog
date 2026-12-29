defmodule Naive.Repo.Migrations.UpdateSettingsStatus do
  use Ecto.Migration

  @disable_ddl_transaction true

  def up do
    execute("ALTER TYPE trading_status ADD VALUE IF NOT EXISTS 'shutdown'")
  end

  # Postgres cannot remove a value from a type.
  def down, do: :ok
end
