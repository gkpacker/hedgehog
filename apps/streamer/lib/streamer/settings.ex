defmodule Streamer.Settings do
  @moduledoc "Reads and changes which symbols are streamed."

  @behaviour Core.ServiceSettings

  import Ecto.Query, only: [from: 2]

  alias Streamer.Repo
  alias Streamer.Schema.Settings

  @impl true
  def started do
    Repo.all(from(s in Settings, where: s.status == :on, select: s.symbol))
  end

  @impl true
  def start(symbol), do: update_status(symbol, :on)

  @impl true
  def stop(symbol), do: update_status(symbol, :off)

  @doc "Adds the symbols that are not there yet, turned off. Returns how many it added."
  @spec add_missing([String.t()]) :: non_neg_integer
  def add_missing(symbols) do
    now = NaiveDateTime.utc_now(:second)
    rows = Enum.map(symbols, &%{symbol: &1, status: :off, inserted_at: now, updated_at: now})
    {count, nil} = Repo.insert_all(Settings, rows, on_conflict: :nothing)

    count
  end

  defp update_status(symbol, status) do
    case Repo.get_by(Settings, symbol: symbol) do
      nil -> {:error, :not_found}
      settings -> settings |> Ecto.Changeset.change(status: status) |> Repo.update()
    end
  end
end
