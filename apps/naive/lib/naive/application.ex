defmodule Naive.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      Naive.Repo,
      Naive.DynamicSymbolSupervisor
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: Naive.Application)
  end
end
