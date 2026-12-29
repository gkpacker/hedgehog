defmodule Streamer.FakeStream do
  @moduledoc """
  A WebSocket server in place of Binance. The test gets `{:connected, path, socket}` for
  each connection.
  """

  import ExUnit.Callbacks

  @doc "Starts the server and points the streamer to it until the test ends."
  def start, do: serve(listen())

  @doc "Points the streamer to an address that accepts connections, but does not answer."
  def listen do
    options = [:binary, active: false, reuseaddr: true, ip: {127, 0, 0, 1}]
    {:ok, listener} = :gen_tcp.listen(0, options)
    {:ok, port} = :inet.port(listener)

    previous = Application.fetch_env!(:streamer, :stream_endpoint)
    on_exit(fn -> Application.put_env(:streamer, :stream_endpoint, previous) end)
    Application.put_env(:streamer, :stream_endpoint, "ws://127.0.0.1:#{port}/ws")

    listener
  end

  @doc "Waits for one connection and closes it."
  def refuse(listener) do
    {:ok, socket} = :gen_tcp.accept(listener, 1_000)
    :gen_tcp.close(socket)
  end

  @doc "Answers the connections from now on."
  def serve(listener) do
    test = self()
    pid = start_supervised!({Task, fn -> accept(listener, test) end})
    :ok = :gen_tcp.controlling_process(listener, pid)
  end

  def send_text(socket, text) when byte_size(text) < 65_536 do
    :ok = :gen_tcp.send(socket, <<1::1, 0::3, 1::4, 126::8, byte_size(text)::16, text::binary>>)
  end

  def send_ping(socket), do: :ok = :gen_tcp.send(socket, <<1::1, 0::3, 9::4, 0::8>>)

  @doc "Waits for the next frame from the client and returns its kind."
  def next_frame(socket) do
    {:ok, <<1::1, 0::3, opcode::4, _rest::bitstring>>} = :gen_tcp.recv(socket, 0, 1_000)

    Map.fetch!(%{8 => :close, 10 => :pong}, opcode)
  end

  def close(socket), do: :gen_tcp.close(socket)

  defp accept(listener, test) do
    {:ok, socket} = :gen_tcp.accept(listener)
    {:ok, request} = :gen_tcp.recv(socket, 0)

    ["GET", path | _rest] = String.split(request, " ")
    [_line, key] = Regex.run(~r/sec-websocket-key: (\S+)/i, request)
    accepted = :crypto.hash(:sha, key <> "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")

    :ok =
      :gen_tcp.send(socket, [
        "HTTP/1.1 101 Switching Protocols\r\nupgrade: websocket\r\nconnection: Upgrade\r\n",
        "sec-websocket-accept: #{Base.encode64(accepted)}\r\n\r\n"
      ])

    send(test, {:connected, path, socket})
    accept(listener, test)
  end
end
