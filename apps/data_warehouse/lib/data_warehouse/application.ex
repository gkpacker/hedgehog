defmodule DataWarehouse.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      DataWarehouse.Repo,
      DataWarehouse.Subscriber.DynamicSupervisor
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: DataWarehouse.Application)
  end
end
