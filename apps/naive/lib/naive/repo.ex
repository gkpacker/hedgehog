defmodule Naive.Repo do
  @moduledoc false

  use Ecto.Repo,
    otp_app: :naive,
    adapter: Ecto.Adapters.Postgres
end
