defmodule DataWarehouse.Repo.Migrations.IndexTradeEventsBySymbolAndTime do
  use Ecto.Migration

  # For the last price of a symbol and for the replay, in a table with millions of trades.
  def change do
    create(index(:trade_events, [:symbol, :trade_time]))
  end
end
