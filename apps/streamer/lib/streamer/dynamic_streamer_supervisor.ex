defmodule Streamer.DynamicStreamerSupervisor do
  @moduledoc "Runs one `Streamer.Binance` for each symbol that is on."

  use Core.ServiceSupervisor, worker: Streamer.Binance, settings: Streamer.Settings
end
