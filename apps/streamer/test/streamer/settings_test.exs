defmodule Streamer.SettingsTest do
  use Streamer.DataCase, async: true

  alias Streamer.Settings

  test "start/1 and stop/1 turn a symbol on and off" do
    Settings.add_missing(["BTCUSDT", "ETHUSDT"])
    assert Settings.started() == []

    assert {:ok, %{symbol: "BTCUSDT", status: :on}} = Settings.start("BTCUSDT")
    assert Settings.started() == ["BTCUSDT"]

    assert {:ok, %{symbol: "BTCUSDT", status: :off}} = Settings.stop("BTCUSDT")
    assert Settings.started() == []
  end

  test "a symbol without settings is refused" do
    assert Settings.start("NOPE") == {:error, :not_found}
    assert Settings.stop("NOPE") == {:error, :not_found}
  end

  test "add_missing/1 does not touch the symbols that are already there" do
    assert Settings.add_missing(["BTCUSDT"]) == 1
    Settings.start("BTCUSDT")

    assert Settings.add_missing(["BTCUSDT", "ETHUSDT"]) == 1
    assert Settings.started() == ["BTCUSDT"]
  end
end
