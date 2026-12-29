defmodule Core.MixProject do
  use Mix.Project

  def project do
    [
      app: :core,
      version: "0.1.0",
      build_path: "../../_build",
      config_path: "../../config/config.exs",
      deps_path: "../../deps",
      lockfile: "../../mix.lock",
      elixir: "~> 1.20",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger],
      mod: {Core.Application, []}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:binance, "~> 2.0.1"},
      # Overrides poison (from binance), which still asks for decimal 2.
      {:decimal, "~> 3.2", override: true},
      # Overrides binance, which still asks for httpoison 2 and its vulnerable hackney 1.
      {:httpoison, "~> 3.0", override: true},
      {:phoenix_pubsub, "~> 2.4"}
    ]
  end
end
