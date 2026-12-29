defmodule Streamer.Repo do
  @moduledoc false

  use Ecto.Repo,
    otp_app: :streamer,
    adapter: Ecto.Adapters.Postgres
end
