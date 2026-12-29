defmodule DataWarehouse.SubscriberSettings do
  @moduledoc "Reads and changes which topics are stored."

  @behaviour Core.ServiceSettings

  import Ecto.Query, only: [from: 2]

  alias DataWarehouse.Repo
  alias DataWarehouse.Schema.SubscriberSettings

  @impl true
  def started do
    Repo.all(from(s in SubscriberSettings, where: s.status == :on, select: s.topic))
  end

  @impl true
  def start(topic), do: put_status(topic, :on)

  @impl true
  def stop(topic), do: put_status(topic, :off)

  defp put_status(topic, status) do
    Repo.insert(%SubscriberSettings{topic: topic, status: status},
      on_conflict: {:replace, [:status, :updated_at]},
      conflict_target: :topic,
      returning: true
    )
  end
end
