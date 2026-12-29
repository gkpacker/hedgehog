defmodule Core.ServiceSupervisor do
  @moduledoc """
  Runs one worker per key, where a key is a symbol or a topic. The settings remember
  which keys are on, so their workers start again with the application.

      defmodule Streamer.DynamicStreamerSupervisor do
        use Core.ServiceSupervisor, worker: Streamer.Binance, settings: Streamer.Settings
      end

  The worker gets the key as its argument and must start with the name
  `Core.Registry.name(worker, key)`. The settings are a `Core.ServiceSettings`.
  """

  use Supervisor

  require Logger

  @type key :: Core.ServiceSettings.key()
  @type service :: %{supervisor: module, worker: module, settings: module}

  @doc """
  Called when `start_worker/1` finds the worker already running, so that it can use
  settings that changed since it started. Does nothing by default.
  """
  @callback settings_updated(settings :: struct) :: :ok

  defmacro __using__(opts) do
    quote do
      @behaviour Core.ServiceSupervisor

      @service %{
        supervisor: __MODULE__,
        worker: unquote(Keyword.fetch!(opts, :worker)),
        settings: unquote(Keyword.fetch!(opts, :settings))
      }

      def child_spec(_opts) do
        %{
          id: __MODULE__,
          type: :supervisor,
          start: {Core.ServiceSupervisor, :start_link, [@service]}
        }
      end

      def start_worker(key), do: Core.ServiceSupervisor.start_worker(@service, key)
      def stop_worker(key), do: Core.ServiceSupervisor.stop_worker(@service, key)

      @impl Core.ServiceSupervisor
      def settings_updated(_settings), do: :ok

      defoverridable settings_updated: 1
    end
  end

  @spec start_link(service) :: Supervisor.on_start()
  def start_link(service) do
    Supervisor.start_link(__MODULE__, service, name: service.supervisor)
  end

  @impl true
  def init(service) do
    children = [
      {DynamicSupervisor, name: workers(service)},
      # A step and not a process. It runs again when the supervisor above restarts,
      # because its workers are gone then.
      %{id: :autostart, start: {__MODULE__, :autostart, [service]}}
    ]

    Supervisor.init(children, strategy: :rest_for_one)
  end

  @doc false
  def autostart(%{worker: worker, settings: settings} = service) do
    for key <- settings.started(), {:error, reason} <- [start_child(service, key)] do
      Logger.error("#{inspect(worker)} did not start for #{key}: #{inspect(reason)}")
    end

    :ignore
  end

  @doc "Turns the key on and starts its worker, or updates the worker already running."
  @spec start_worker(service, key) :: {:ok, pid} | {:error, term}
  def start_worker(%{worker: worker, settings: settings} = service, key) do
    with {:ok, current_settings} <- settings.start(key) do
      case Core.Registry.whereis(worker, key) do
        nil ->
          start_new_worker(service, key)

        pid ->
          Logger.warning("#{inspect(worker)} was already running for #{key}")
          :ok = service.supervisor.settings_updated(current_settings)
          {:ok, pid}
      end
    end
  end

  @doc "Turns the key off and stops its worker."
  @spec stop_worker(service, key) :: {:ok, struct} | {:error, :not_found}
  def stop_worker(%{worker: worker, settings: settings} = service, key) do
    with {:ok, current_settings} <- settings.stop(key) do
      case Core.Registry.whereis(worker, key) do
        nil ->
          Logger.warning("#{inspect(worker)} was not running for #{key}")

        pid ->
          Logger.info("Stopping #{inspect(worker)} for #{key}")
          DynamicSupervisor.terminate_child(workers(service), pid)
      end

      {:ok, current_settings}
    end
  end

  defp start_new_worker(service, key) do
    case start_child(service, key) do
      {:ok, pid} ->
        {:ok, pid}

      {:error, reason} ->
        # Otherwise it would start by itself with the application.
        service.settings.stop(key)
        {:error, reason}
    end
  end

  defp start_child(%{worker: worker} = service, key) do
    Logger.info("Starting #{inspect(worker)} for #{key}")

    case DynamicSupervisor.start_child(workers(service), {worker, key}) do
      {:ok, pid} -> {:ok, pid}
      {:error, {:already_started, pid}} -> {:ok, pid}
      {:error, reason} -> {:error, reason}
    end
  end

  defp workers(%{supervisor: supervisor}), do: Module.concat(supervisor, Workers)
end
