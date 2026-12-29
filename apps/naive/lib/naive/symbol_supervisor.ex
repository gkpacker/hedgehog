defmodule Naive.SymbolSupervisor do
  @moduledoc """
  The processes that trade one symbol: a `Naive.Leader` and its traders.

  They all restart together, because the leader is the only one that knows the
  traders. When the leader finishes, the others stop with it. The supervisor is
  transient, so a symbol that keeps crashing stops alone and the others go on.
  """

  use Supervisor, restart: :transient

  def start_link(symbol) do
    Supervisor.start_link(__MODULE__, symbol, name: Core.Registry.name(__MODULE__, symbol))
  end

  @doc "The name of the supervisor of the traders of a symbol."
  def traders(symbol), do: Core.Registry.name(Naive.Trader, symbol)

  @impl true
  def init(symbol) do
    children = [
      {DynamicSupervisor, name: traders(symbol)},
      {Naive.Leader, symbol}
    ]

    Supervisor.init(children, strategy: :one_for_all, auto_shutdown: :any_significant)
  end
end
