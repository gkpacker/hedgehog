defmodule Streamer.DataCase do
  @moduledoc "For the tests that use the database. What a test writes is undone at its end."

  use ExUnit.CaseTemplate

  alias Ecto.Adapters.SQL.Sandbox

  setup tags do
    owner = Sandbox.start_owner!(Streamer.Repo, shared: not tags[:async])
    on_exit(fn -> Sandbox.stop_owner(owner) end)
  end
end
