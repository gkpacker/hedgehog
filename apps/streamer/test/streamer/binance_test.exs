defmodule Streamer.BinanceTest do
  use ExUnit.Case, async: false

  alias Core.TradeEvent
  alias Streamer.{Binance, FakeStream}

  @trade ~s({
    "e": "trade", "E": 1672515782136, "s": "BTCUSDT", "t": 7075732209,
    "p": "48589.13000000", "q": "0.00196000", "T": 1672515782130, "m": true, "M": true
  })

  # The first new attempt comes after one second.
  @reconnection_ms 3_000

  setup do
    Core.PubSub.subscribe("trade_events:BTCUSDT")
  end

  test "broadcasts the trades of the symbol" do
    FakeStream.start()
    start_supervised!({Binance, "BTCUSDT"})

    assert_receive {:connected, "/ws/btcusdt@trade", socket}
    FakeStream.send_text(socket, @trade)

    assert_receive %TradeEvent{} = event

    assert event == %TradeEvent{
             event_type: "trade",
             event_time: 1_672_515_782_136,
             symbol: "BTCUSDT",
             trade_id: 7_075_732_209,
             price: Decimal.new("48589.13000000"),
             quantity: Decimal.new("0.00196000"),
             trade_time: 1_672_515_782_130,
             buyer_market_maker: true
           }
  end

  test "goes on after a message that is not a trade" do
    FakeStream.start()
    pid = start_supervised!({Binance, "BTCUSDT"})
    assert_receive {:connected, _path, socket}

    FakeStream.send_text(socket, ~s({"e": "serverShutdown", "E": 1770123456789}))
    FakeStream.send_text(socket, "not json")
    FakeStream.send_text(socket, @trade)

    assert_receive %TradeEvent{trade_id: 7_075_732_209}
    assert Core.Registry.whereis(Binance, "BTCUSDT") == pid
  end

  test "connects again when Binance closes the connection" do
    FakeStream.start()
    pid = start_supervised!({Binance, "BTCUSDT"})
    assert_receive {:connected, _path, socket}

    FakeStream.close(socket)

    assert_receive {:connected, _path, new_socket}, @reconnection_ms
    FakeStream.send_text(new_socket, @trade)
    assert_receive %TradeEvent{}
    assert Core.Registry.whereis(Binance, "BTCUSDT") == pid
  end

  test "starts without a connection and gets one when Binance is back" do
    listener = FakeStream.listen()
    pid = start_supervised!({Binance, "BTCUSDT"})
    FakeStream.refuse(listener)

    FakeStream.serve(listener)

    assert_receive {:connected, _path, _socket}, @reconnection_ms
    assert Core.Registry.whereis(Binance, "BTCUSDT") == pid
    stop_supervised!(Binance)
  end

  test "replaces a connection that went silent" do
    FakeStream.start()
    pid = start_supervised!({Binance, "BTCUSDT"})
    assert_receive {:connected, _path, socket}

    send(pid, :check_silence)
    send(pid, :check_silence)

    assert FakeStream.next_frame(socket) == :close
    FakeStream.close(socket)

    # The new connection has the whole time again.
    assert_receive {:connected, _path, new_socket}, @reconnection_ms
    send(pid, :check_silence)
    assert_open(new_socket)
  end

  test "keeps a connection that has trades or pings" do
    FakeStream.start()
    pid = start_supervised!({Binance, "BTCUSDT"})
    assert_receive {:connected, _path, socket}

    send(pid, :check_silence)
    FakeStream.send_ping(socket)
    assert FakeStream.next_frame(socket) == :pong

    send(pid, :check_silence)
    assert_open(socket)

    send(pid, :check_silence)
    assert_open(socket)
  end

  # After it closes a connection, the client ignores what still comes.
  defp assert_open(socket) do
    FakeStream.send_text(socket, @trade)
    assert_receive %TradeEvent{}
  end
end
