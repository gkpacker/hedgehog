defmodule Naive do
  @moduledoc """
  Trades each symbol with the strategy and the settings of `Naive.Schema.Settings`.
  The symbols that are on start again with the application.
  """

  alias Naive.{DynamicSymbolSupervisor, Settings}

  @doc """
  Starts to trade the symbol. When it is already trading, its next purchases use the
  settings that are in the database now.
  """
  @spec start_trading(String.t()) :: {:ok, pid} | {:error, term}
  def start_trading(symbol) do
    symbol |> String.upcase() |> DynamicSymbolSupervisor.start_worker()
  end

  @doc """
  Stops at once. The orders that are open stay open in the exchange, and the bot
  forgets them. Use `shutdown_trading/1` to finish them first.
  """
  @spec stop_trading(String.t()) :: {:ok, Naive.Schema.Settings.t()} | {:error, :not_found}
  def stop_trading(symbol) do
    symbol |> String.upcase() |> DynamicSymbolSupervisor.stop_worker()
  end

  @doc "Finishes the trades that already bought or are buying, and then stops."
  @spec shutdown_trading(String.t()) :: {:ok, Naive.Schema.Settings.t()} | {:error, :not_found}
  def shutdown_trading(symbol) do
    symbol |> String.upcase() |> DynamicSymbolSupervisor.shutdown_worker()
  end

  @doc """
  Changes how the bot trades the symbol, from its next purchase on. `Naive.Schema.Settings`
  explains the settings, and `mix naive.backtest` tries them with the prices of the past.

      Naive.update_settings("BTCBRL", budget: 100, profit_interval: "0.01")
  """
  @spec update_settings(String.t(), keyword) ::
          {:ok, Naive.Schema.Settings.t()} | {:error, :not_found | Ecto.Changeset.t()}
  def update_settings(symbol, changes) do
    symbol |> String.upcase() |> DynamicSymbolSupervisor.update_settings(changes)
  end

  @doc """
  Writes the defaults in `config :naive, trading: %{defaults: settings}` over the
  settings of all symbols. A symbol that is trading uses them after the next
  `start_trading/1`.
  """
  @spec update_all_settings() :: {non_neg_integer, nil}
  def update_all_settings, do: Settings.overwrite_with_defaults()
end
