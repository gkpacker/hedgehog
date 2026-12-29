defmodule Core.Candles do
  @moduledoc """
  The prices of the past, minute by minute, from the public files of Binance.

  There is one file for each month of a symbol. Binance publishes it in the first days of
  the next month, and nobody needs an account to download it.
  """

  alias Decimal, as: D

  @decimals 8
  @download_timeout_ms 60_000

  @typedoc "In units of 0.00000001, because comparing integers is much faster than decimals."
  @type price :: non_neg_integer

  @type candle :: {open :: price, high :: price, low :: price, close :: price}

  @doc """
  Downloads all the months from the one of `first` to the one of `last`. Returns a list of
  candles for each month.
  """
  @spec fetch(String.t(), Date.t(), Date.t()) ::
          {:ok, [[candle]]} | {:error, {reason :: term, url :: String.t()}}
  def fetch(symbol, first, last) do
    results =
      first
      |> Date.beginning_of_month()
      |> Stream.iterate(&Date.shift(&1, month: 1))
      |> Enum.take_while(&(Date.compare(&1, last) != :gt))
      |> Task.async_stream(&fetch_month(symbol, &1), timeout: 2 * @download_timeout_ms)
      |> Enum.map(fn {:ok, result} -> result end)

    with nil <- Enum.find(results, &match?({:error, _reason}, &1)) do
      {:ok, Enum.map(results, fn {:ok, candles} -> candles end)}
    end
  end

  @spec to_decimal(price) :: D.t()
  def to_decimal(price), do: D.new(1, price, -@decimals)

  @doc "Rounds up, so that the same whole prices stay below the result."
  @spec from_decimal(D.t()) :: price
  def from_decimal(price) do
    price |> D.mult(D.new(1, 1, @decimals)) |> D.round(0, :ceiling) |> D.to_integer()
  end

  defp fetch_month(symbol, date) do
    file = "#{symbol}-1m-#{Calendar.strftime(date, "%Y-%m")}.zip"
    url = "#{endpoint()}/data/spot/monthly/klines/#{symbol}/1m/#{file}"

    case HTTPoison.get(url, [], recv_timeout: @download_timeout_ms) do
      {:ok, %{status_code: 200, body: zip}} ->
        {:ok, [{_name, csv}]} = :zip.unzip(zip, [:memory])
        {:ok, parse(csv)}

      {:ok, %{status_code: status}} ->
        {:error, {{:http_status, status}, url}}

      {:error, %{reason: reason}} ->
        {:error, {reason, url}}
    end
  end

  defp parse(csv) do
    for line <- String.split(csv, "\n", trim: true) do
      [_time, prices] = String.split(line, ",", parts: 2)
      {open, prices} = parse_price(prices, 0)
      {high, prices} = parse_price(prices, 0)
      {low, prices} = parse_price(prices, 0)
      {close, _others} = parse_price(prices, 0)

      {open, high, low, close}
    end
  end

  # The files always have 8 decimals. By hand, because a year has two million prices.
  defp parse_price(<<digit, rest::binary>>, whole) when digit in ?0..?9 do
    parse_price(rest, whole * 10 + digit - ?0)
  end

  defp parse_price(<<?., decimals::binary-size(@decimals), ?,, rest::binary>>, whole) do
    {whole * 100_000_000 + String.to_integer(decimals), rest}
  end

  defp endpoint, do: Application.fetch_env!(:core, :candles_endpoint)
end
