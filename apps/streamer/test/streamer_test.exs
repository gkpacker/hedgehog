defmodule StreamerTest do
  use Streamer.DataCase, async: false

  alias Streamer.{Binance, FakeStream, Settings}

  setup do
    FakeStream.start()
    on_exit(fn -> Enum.each(Settings.started(), &Streamer.stop_streaming/1) end)
  end

  test "start_streaming/1 and stop_streaming/1 connect and disconnect the symbol" do
    Settings.add_missing(["BTCUSDT"])

    assert {:ok, pid} = Streamer.start_streaming("btcusdt")
    assert_receive {:connected, "/ws/btcusdt@trade", socket}
    assert Settings.started() == ["BTCUSDT"]

    assert {:ok, %{status: :off}} = Streamer.stop_streaming("btcusdt")
    refute Process.alive?(pid)
    assert :gen_tcp.recv(socket, 0, 1_000) == {:error, :closed}
    assert Settings.started() == []
  end

  test "starting a symbol twice keeps the first connection" do
    Settings.add_missing(["BTCUSDT"])
    {:ok, pid} = Streamer.start_streaming("BTCUSDT")
    assert_receive {:connected, _path, _socket}

    assert Streamer.start_streaming("BTCUSDT") == {:ok, pid}
    refute_received {:connected, _path, _socket}
    Streamer.stop_streaming("BTCUSDT")
  end

  test "a symbol without settings is refused" do
    assert Streamer.start_streaming("NOPE") == {:error, :not_found}
    assert Streamer.stop_streaming("NOPE") == {:error, :not_found}
  end

  test "all the symbols come back when Binance closes their connections together" do
    symbols = ["ADAUSDT", "BTCUSDT", "ETHUSDT", "LTCUSDT", "XRPUSDT"]
    Settings.add_missing(symbols)
    for symbol <- symbols, do: {:ok, _pid} = Streamer.start_streaming(symbol)

    sockets =
      for _symbol <- symbols do
        assert_receive {:connected, _path, socket}
        socket
      end

    Enum.each(sockets, &FakeStream.close/1)

    paths =
      for _symbol <- symbols do
        assert_receive {:connected, path, _socket}, 3_000
        path
      end

    assert Enum.sort(paths) == [
             "/ws/adausdt@trade",
             "/ws/btcusdt@trade",
             "/ws/ethusdt@trade",
             "/ws/ltcusdt@trade",
             "/ws/xrpusdt@trade"
           ]

    assert Enum.all?(symbols, &Core.Registry.whereis(Binance, &1))
    Enum.each(symbols, &Streamer.stop_streaming/1)
  end
end
