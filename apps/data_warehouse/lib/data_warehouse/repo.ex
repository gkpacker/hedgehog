defmodule DataWarehouse.Repo do
  @moduledoc false

  use Ecto.Repo,
    otp_app: :data_warehouse,
    adapter: Ecto.Adapters.Postgres
end
