defmodule Streamer do
  @moduledoc """
  Receives the trades of each symbol from Binance and broadcasts them to the other
  apps. The symbols that are on start again with the application.
  """

  alias Streamer.DynamicStreamerSupervisor

  @spec start_streaming(String.t()) :: {:ok, pid} | {:error, term}
  def start_streaming(symbol) do
    symbol |> String.upcase() |> DynamicStreamerSupervisor.start_worker()
  end

  @spec stop_streaming(String.t()) :: {:ok, Streamer.Schema.Settings.t()} | {:error, :not_found}
  def stop_streaming(symbol) do
    symbol |> String.upcase() |> DynamicStreamerSupervisor.stop_worker()
  end
end
