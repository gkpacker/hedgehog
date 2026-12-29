defmodule DataWarehouse.SubscriberSettingsTest do
  use DataWarehouse.DataCase, async: true

  alias DataWarehouse.SubscriberSettings

  test "remembers which topics are on" do
    assert {:ok, %{topic: "orders:BTCUSDT", status: :on}} =
             SubscriberSettings.start("orders:BTCUSDT")

    assert {:ok, %{status: :on}} = SubscriberSettings.start("orders:ETHUSDT")
    assert {:ok, %{status: :off}} = SubscriberSettings.stop("orders:ETHUSDT")

    assert SubscriberSettings.started() == ["orders:BTCUSDT"]
  end

  test "changes the row of the topic, and does not replace it" do
    {:ok, %{id: id}} = SubscriberSettings.start("orders:BTCUSDT")

    assert {:ok, %{id: ^id}} = SubscriberSettings.stop("orders:BTCUSDT")
    assert {:ok, %{id: ^id}} = SubscriberSettings.start("orders:BTCUSDT")
  end
end
