defmodule Core.Registry do
  @moduledoc """
  Names the processes that exist once per symbol or per topic.
  """

  @type key :: String.t()

  @doc false
  def child_spec(_opts), do: Registry.child_spec(keys: :unique, name: __MODULE__)

  @doc "The `:name` with which the process of `module` for `key` must start."
  @spec name(module, key) :: {:via, module, {module, {module, key}}}
  def name(module, key), do: {:via, Registry, {__MODULE__, {module, key}}}

  @doc "The process of `module` for `key`, or `nil` when it is not running."
  @spec whereis(module, key) :: pid | nil
  def whereis(module, key), do: module |> name(key) |> GenServer.whereis()
end
