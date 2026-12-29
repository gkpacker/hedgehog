defmodule Core.FakeBinance do
  @moduledoc """
  An HTTP server in place of Binance. It sends each request to the test as
  `{:request, method, path, params}`.
  """

  import ExUnit.Callbacks

  @doc """
  Starts the server and points everything that calls Binance to it until the test ends.

  `answer` is the body of every answer, or a function that takes the path and returns the
  status and the body.
  """
  def answer_with(body) when is_binary(body), do: answer_with(fn _path -> {200, body} end)

  def answer_with(answer) when is_function(answer, 1) do
    options = [:binary, active: false, reuseaddr: true, ip: {127, 0, 0, 1}]
    {:ok, listener} = :gen_tcp.listen(0, options)
    {:ok, port} = :inet.port(listener)
    test = self()

    pid = start_supervised!({Task, fn -> serve(listener, test, answer) end})
    :ok = :gen_tcp.controlling_process(listener, pid)

    previous = [
      binance: Application.get_all_env(:binance),
      core: Application.get_all_env(:core)
    ]

    on_exit(fn -> Application.put_all_env(previous) end)
    Application.put_env(:binance, :end_point, "http://127.0.0.1:#{port}")
    Application.put_env(:core, :candles_endpoint, "http://127.0.0.1:#{port}")

    :ok
  end

  defp serve(listener, test, answer) do
    {:ok, socket} = :gen_tcp.accept(listener)
    {:ok, request} = :gen_tcp.recv(socket, 0)

    [method, target | _rest] = String.split(request, " ")
    uri = URI.parse(target)
    send(test, {:request, method, uri.path, URI.decode_query(uri.query || "")})

    {status, body} = answer.(uri.path)

    :ok =
      :gen_tcp.send(socket, [
        "HTTP/1.1 #{status} Fake\r\ncontent-type: application/json\r\nconnection: close\r\n",
        "content-length: #{byte_size(body)}\r\n\r\n",
        body
      ])

    :gen_tcp.close(socket)
    serve(listener, test, answer)
  end
end
