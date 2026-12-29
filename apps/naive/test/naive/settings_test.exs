defmodule Naive.SettingsTest do
  use Naive.DataCase, async: true

  alias Naive.Settings

  # These are the defaults in config.exs.
  defp assert_defaults(settings) do
    assert settings.chunks == 2
    assert Decimal.equal?(settings.budget, 200)
    assert Decimal.equal?(settings.buy_down_interval, "0.0005")
    assert Decimal.equal?(settings.profit_interval, "0.0012")
    assert Decimal.equal?(settings.rebuy_interval, "0.005")
  end

  test "add_missing/1 adds the symbols turned off and with the defaults" do
    assert Settings.add_missing(["BTCUSDT", "ETHUSDT"]) == 2

    assert {:ok, settings} = Settings.fetch("BTCUSDT")
    assert settings.status == :off
    assert_defaults(settings)
  end

  test "add_missing/1 does not touch the symbols that are already there" do
    Settings.add_missing(["BTCUSDT"])
    {:ok, started} = Settings.start("BTCUSDT")

    assert Settings.add_missing(["BTCUSDT", "ETHUSDT"]) == 1
    assert Settings.fetch("BTCUSDT") == {:ok, started}
  end

  test "each status is stored, and only the symbols that are on start by themselves" do
    Settings.add_missing(["BTCUSDT", "ETHUSDT", "LTCUSDT"])

    assert {:ok, %{status: :on}} = Settings.start("BTCUSDT")
    assert {:ok, %{status: :shutdown}} = Settings.shutdown("ETHUSDT")
    assert {:ok, %{status: :off}} = Settings.stop("LTCUSDT")

    assert {:ok, %{status: :shutdown}} = Settings.fetch("ETHUSDT")
    assert Settings.started() == ["BTCUSDT"]
  end

  test "finish_shutdown/1 turns the symbol off, unless it was started again" do
    Settings.add_missing(["BTCUSDT", "ETHUSDT"])
    Settings.shutdown("BTCUSDT")
    Settings.start("ETHUSDT")

    assert Settings.finish_shutdown("BTCUSDT") == :ok
    assert {:ok, %{status: :off}} = Settings.fetch("BTCUSDT")

    assert Settings.finish_shutdown("ETHUSDT") == {:error, :started_again}
    assert {:ok, %{status: :on}} = Settings.fetch("ETHUSDT")
  end

  test "update/2 changes only what it gets, in any kind of number" do
    Settings.add_missing(["BTCBRL"])

    assert {:ok, _settings} =
             Settings.update("BTCBRL", budget: 100, chunks: "3", profit_interval: 0.01)

    assert {:ok, settings} = Settings.fetch("BTCBRL")
    assert settings.chunks == 3
    assert Decimal.equal?(settings.budget, 100)
    assert Decimal.equal?(settings.profit_interval, "0.01")
    assert Decimal.equal?(settings.rebuy_interval, "0.005")
    assert settings.status == :off
  end

  test "update/2 refuses settings with which the bot cannot trade" do
    Settings.add_missing(["BTCBRL"])
    {:ok, before} = Settings.fetch("BTCBRL")

    for {name, value} <- [
          chunks: 0,
          budget: 0,
          budget: nil,
          buy_down_interval: 1,
          profit_interval: "-0.01",
          profit_interval: 1,
          rebuy_interval: 1
        ] do
      assert {:error, %{errors: [{^name, _reason}]}} = Settings.update("BTCBRL", [{name, value}])
    end

    assert_raise ArgumentError, ~r/bugdet/, fn -> Settings.update("BTCBRL", bugdet: 100) end
    # The status has its own functions, which also start and stop the bot.
    assert_raise ArgumentError, ~r/status/, fn -> Settings.update("BTCBRL", status: :on) end

    assert Settings.fetch("BTCBRL") == {:ok, before}
  end

  test "customize_defaults/1 changes the defaults without storing them" do
    assert {:ok, settings} = Settings.customize_defaults([])
    assert_defaults(settings)

    assert {:ok, settings} = Settings.customize_defaults(budget: "100")
    assert Decimal.equal?(settings.budget, 100)
    assert settings.chunks == 2

    assert {:error, %{errors: [budget: _reason]}} = Settings.customize_defaults(budget: "-1")
  end

  test "a symbol without settings is refused" do
    assert Settings.fetch("NOPE") == {:error, :not_found}
    assert Settings.start("NOPE") == {:error, :not_found}
    assert Settings.stop("NOPE") == {:error, :not_found}
    assert Settings.shutdown("NOPE") == {:error, :not_found}
    assert Settings.update("NOPE", budget: 100) == {:error, :not_found}
  end

  test "overwrite_with_defaults/0 changes how all the symbols trade, but not their status" do
    Settings.add_missing(["BTCUSDT", "ETHUSDT"])
    {:ok, started} = Settings.start("BTCUSDT")
    started |> Ecto.Changeset.change(chunks: 9, budget: Decimal.new(1)) |> Naive.Repo.update!()

    assert Naive.update_all_settings() == {2, nil}

    assert {:ok, settings} = Settings.fetch("BTCUSDT")
    assert settings.status == :on
    assert_defaults(settings)
  end
end
