defmodule Naive.Settings do
  @moduledoc "Reads and changes the trading settings of each symbol."

  @behaviour Core.ServiceSettings

  import Ecto.Query, only: [from: 2]

  alias Naive.Repo
  alias Naive.Schema.Settings

  @impl true
  def started do
    Repo.all(from(s in Settings, where: s.status == :on, select: s.symbol))
  end

  @spec fetch(String.t()) :: {:ok, Settings.t()} | {:error, :not_found}
  def fetch(symbol) do
    case Repo.get_by(Settings, symbol: symbol) do
      nil -> {:error, :not_found}
      settings -> {:ok, settings}
    end
  end

  @impl true
  def start(symbol), do: update_status(symbol, :on)

  @impl true
  def stop(symbol), do: update_status(symbol, :off)

  @spec shutdown(String.t()) :: {:ok, Settings.t()} | {:error, :not_found}
  def shutdown(symbol), do: update_status(symbol, :shutdown)

  @doc "Turns the symbol off after a shutdown, unless somebody started it again meanwhile."
  @spec finish_shutdown(String.t()) :: :ok | {:error, :started_again}
  def finish_shutdown(symbol) do
    not_started = from(s in Settings, where: s.symbol == ^symbol and s.status != :on)

    case Repo.update_all(not_started, set: [status: :off, updated_at: now()]) do
      {1, nil} -> :ok
      {0, nil} -> {:error, :started_again}
    end
  end

  @spec update(String.t(), keyword) ::
          {:ok, Settings.t()} | {:error, :not_found | Ecto.Changeset.t()}
  def update(symbol, changes) do
    with {:ok, settings} <- fetch(symbol) do
      settings |> Settings.changeset(changes) |> Repo.update()
    end
  end

  @doc "The default settings with these changes. It does not store them."
  @spec customize_defaults(keyword) :: {:ok, Settings.t()} | {:error, Ecto.Changeset.t()}
  def customize_defaults(changes) do
    %Settings{}
    |> Settings.changeset(defaults() |> Map.to_list() |> Keyword.merge(changes))
    |> Ecto.Changeset.apply_action(:validate)
  end

  @doc "Adds the symbols that are not there yet, turned off and with the default settings."
  @spec add_missing([String.t()]) :: non_neg_integer
  def add_missing(symbols) do
    now = now()
    new_row = Map.merge(defaults(), %{status: :off, inserted_at: now, updated_at: now})
    rows = Enum.map(symbols, &Map.put(new_row, :symbol, &1))
    {count, nil} = Repo.insert_all(Settings, rows, on_conflict: :nothing)

    count
  end

  @spec overwrite_with_defaults() :: {non_neg_integer, nil}
  def overwrite_with_defaults do
    Repo.update_all(Settings, set: Map.to_list(defaults()))
  end

  defp defaults, do: Application.fetch_env!(:naive, :trading).defaults

  defp now, do: NaiveDateTime.utc_now(:second)

  defp update_status(symbol, status) do
    with {:ok, settings} <- fetch(symbol) do
      settings |> Ecto.Changeset.change(status: status) |> Repo.update()
    end
  end
end
