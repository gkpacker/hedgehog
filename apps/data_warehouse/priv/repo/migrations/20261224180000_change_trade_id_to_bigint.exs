defmodule DataWarehouse.Repo.Migrations.ChangeTradeIdToBigint do
  use Ecto.Migration

  # The trade ids of symbols such as BTCUSDT no longer fit in 4 bytes.
  def change do
    alter table(:trade_events) do
      modify(:trade_id, :bigint, from: :integer)
    end
  end
end
