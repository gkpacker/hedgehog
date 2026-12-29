defmodule DataWarehouse.Repo.Migrations.AddSymbolToOrdersKey do
  use Ecto.Migration

  # The orders of two symbols can have the same id.
  def up do
    execute("ALTER TABLE orders DROP CONSTRAINT orders_pkey, ADD PRIMARY KEY (symbol, order_id)")
  end

  def down do
    execute("""
    ALTER TABLE orders
      DROP CONSTRAINT orders_pkey,
      ADD PRIMARY KEY (order_id),
      ALTER COLUMN symbol DROP NOT NULL
    """)
  end
end
