defmodule Streamer.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      Streamer.Repo,
      Streamer.DynamicStreamerSupervisor
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: Streamer.Application)
  end
end
