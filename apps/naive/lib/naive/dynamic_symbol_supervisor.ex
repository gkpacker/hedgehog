defmodule Naive.DynamicSymbolSupervisor do
  @moduledoc "Runs one `Naive.SymbolSupervisor` for each symbol that is on."

  use Core.ServiceSupervisor, worker: Naive.SymbolSupervisor, settings: Naive.Settings

  alias Naive.{Leader, Settings, SymbolSupervisor}

  @impl Core.ServiceSupervisor
  def settings_updated(settings), do: Leader.update_settings(settings)

  @doc "Changes the settings, also for the next purchases of a symbol that is trading."
  def update_settings(symbol, changes) do
    with {:ok, settings} <- Settings.update(symbol, changes) do
      # Nobody gets it when the symbol is not trading.
      :ok = Leader.update_settings(settings)
      {:ok, settings}
    end
  end

  @doc "Lets the current trades finish. The leader turns the symbol off after them."
  def shutdown_worker(symbol) do
    case Core.Registry.whereis(SymbolSupervisor, symbol) do
      nil ->
        stop_worker(symbol)

      _pid ->
        with {:ok, settings} <- Settings.shutdown(symbol) do
          :ok = Leader.update_settings(settings)
          {:ok, settings}
        end
    end
  end
end
