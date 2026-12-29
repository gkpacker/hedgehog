defmodule Core.ServiceSettings do
  @moduledoc """
  Remembers which workers of a `Core.ServiceSupervisor` are on. A key is a symbol or
  a topic.
  """

  @type key :: String.t()

  @doc "The keys that are on."
  @callback started() :: [key]

  @doc "Turns the key on and returns its current settings."
  @callback start(key) :: {:ok, struct} | {:error, :not_found}

  @doc "Turns the key off."
  @callback stop(key) :: {:ok, struct} | {:error, :not_found}
end
