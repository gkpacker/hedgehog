defmodule Core.ServiceSupervisorTest do
  use ExUnit.Case, async: false

  defmodule Settings do
    @moduledoc false
    @behaviour Core.ServiceSettings

    use Agent

    defstruct [:key, :status]

    def start_link(statuses), do: Agent.start_link(fn -> statuses end, name: __MODULE__)

    def all, do: Agent.get(__MODULE__, & &1)

    @impl true
    def started, do: for({key, :on} <- all(), do: key)

    @impl true
    def start(key), do: update(key, :on)

    @impl true
    def stop(key), do: update(key, :off)

    defp update(key, status) do
      Agent.get_and_update(__MODULE__, fn statuses ->
        case statuses do
          %{^key => _old} ->
            {{:ok, %__MODULE__{key: key, status: status}}, %{statuses | key => status}}

          %{} ->
            {{:error, :not_found}, statuses}
        end
      end)
    end
  end

  defmodule Worker do
    @moduledoc false
    use GenServer

    def start_link(key) do
      GenServer.start_link(__MODULE__, key, name: Core.Registry.name(__MODULE__, key))
    end

    @impl true
    def init("broken"), do: {:stop, :broken}

    def init(key) do
      send(Core.ServiceSupervisorTest, {:started, key, self()})
      {:ok, key}
    end
  end

  defmodule Service do
    @moduledoc false
    use Core.ServiceSupervisor, worker: Worker, settings: Settings

    @impl true
    def settings_updated(settings) do
      send(Core.ServiceSupervisorTest, {:settings_updated, settings})
      :ok
    end
  end

  setup do
    Process.register(self(), __MODULE__)
    :ok
  end

  defp start_service(statuses) do
    start_supervised!({Settings, statuses})
    start_supervised!(Service)
    :ok
  end

  defp kill(pid) do
    ref = Process.monitor(pid)
    Process.exit(pid, :kill)
    assert_receive {:DOWN, ^ref, :process, ^pid, :killed}
  end

  describe "start_worker/1" do
    test "starts the worker and turns the key on" do
      start_service(%{"a" => :off, "b" => :off})

      assert {:ok, pid} = Service.start_worker("a")
      assert_received {:started, "a", ^pid}
      assert Core.Registry.whereis(Worker, "a") == pid
      assert Settings.all() == %{"a" => :on, "b" => :off}
    end

    test "keeps the worker that is running and tells the service its settings" do
      start_service(%{"a" => :off})
      {:ok, pid} = Service.start_worker("a")

      assert Service.start_worker("a") == {:ok, pid}
      assert_received {:settings_updated, %Settings{key: "a", status: :on}}
    end

    test "refuses a key that has no settings" do
      start_service(%{"a" => :off})

      assert Service.start_worker("unknown") == {:error, :not_found}
      refute_received {:started, _key, _pid}
    end

    test "leaves the key off when the worker does not start" do
      start_service(%{"broken" => :off})

      assert Service.start_worker("broken") == {:error, :broken}
      assert Settings.all() == %{"broken" => :off}
    end
  end

  describe "stop_worker/1" do
    test "stops the worker and turns the key off" do
      start_service(%{"a" => :off})
      {:ok, pid} = Service.start_worker("a")

      assert {:ok, %Settings{key: "a", status: :off}} = Service.stop_worker("a")
      refute Process.alive?(pid)
      assert Core.Registry.whereis(Worker, "a") == nil
      assert Settings.all() == %{"a" => :off}
    end

    test "turns the key off even when its worker is not running" do
      start_service(%{"a" => :off})
      Settings.start("a")

      assert {:ok, %Settings{status: :off}} = Service.stop_worker("a")
      assert Settings.all() == %{"a" => :off}
    end

    test "refuses a key that has no settings" do
      start_service(%{})

      assert Service.stop_worker("unknown") == {:error, :not_found}
    end
  end

  describe "the workers of the keys that are on" do
    test "start with the service, even when one of them fails" do
      start_service(%{"a" => :on, "b" => :off, "broken" => :on, "c" => :on})

      assert_receive {:started, "a", _pid}
      assert_receive {:started, "c", _pid}
      refute_received {:started, "b", _pid}
    end

    test "start again after a crash" do
      start_service(%{"a" => :on})
      assert_receive {:started, "a", pid}

      kill(pid)

      assert_receive {:started, "a", new_pid}
      assert Core.Registry.whereis(Worker, "a") == new_pid
    end

    test "start again after their supervisor restarts" do
      start_service(%{"a" => :on, "b" => :on})
      assert_receive {:started, "a", _pid}
      assert_receive {:started, "b", _pid}

      kill(Process.whereis(Service.Workers))

      assert_receive {:started, "a", _pid}
      assert_receive {:started, "b", _pid}
    end
  end
end
