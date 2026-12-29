defmodule Naive.MixProject do
  use Mix.Project

  def project do
    [
      app: :naive,
      version: "0.1.0",
      build_path: "../../_build",
      config_path: "../../config/config.exs",
      deps_path: "../../deps",
      lockfile: "../../mix.lock",
      elixir: "~> 1.20",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps()
    ]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger],
      mod: {Naive.Application, []}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]

  defp aliases do
    [test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"]]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:binance_mock, in_umbrella: true},
      {:core, in_umbrella: true},
      # Overrides poison (from core, by binance), which still asks for decimal 2.
      {:decimal, "~> 3.2", override: true},
      {:ecto_sql, "~> 3.15"},
      {:mox, "~> 1.3", only: :test},
      {:postgrex, ">= 0.0.0"}
    ]
  end
end
