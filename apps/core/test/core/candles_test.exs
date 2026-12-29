defmodule Core.CandlesTest do
  use ExUnit.Case, async: false

  alias Core.{Candles, FakeBinance}

  @first_month """
  1767225600000000,482000.00000000,482500.50000000,481999.00000000,482100.00000000,0.01,1767225659999999,4821.0,3,0.01,2410.5,0
  1767225660000000,482100.00000000,482100.00000000,0.00000123,482050.10000000,0.02,1767225719999999,9641.0,2,0.01,4820.5,0
  """

  @second_month """
  1769904000000000,1.00000000,2.00000000,0.50000000,1.50000000,0.01,1769904059999999,1.0,1,0.01,1.0,0
  """

  defp zip(csv) do
    {:ok, {_name, zip}} = :zip.create(~c"month.zip", [{~c"month.csv", csv}], [:memory])
    zip
  end

  test "fetch/3 returns the candles of each month, in order" do
    FakeBinance.answer_with(fn
      "/data/spot/monthly/klines/BTCBRL/1m/BTCBRL-1m-2025-12.zip" -> {200, zip(@first_month)}
      "/data/spot/monthly/klines/BTCBRL/1m/BTCBRL-1m-2026-01.zip" -> {200, zip(@second_month)}
    end)

    assert Candles.fetch("BTCBRL", ~D[2025-12-31], ~D[2026-01-01]) ==
             {:ok,
              [
                [
                  {48_200_000_000_000, 48_250_050_000_000, 48_199_900_000_000,
                   48_210_000_000_000},
                  {48_210_000_000_000, 48_210_000_000_000, 123, 48_205_010_000_000}
                ],
                [{100_000_000, 200_000_000, 50_000_000, 150_000_000}]
              ]}
  end

  test "fetch/3 tells which file does not exist" do
    FakeBinance.answer_with(fn path ->
      if path =~ "2026-01", do: {200, zip(@first_month)}, else: {404, "NoSuchKey"}
    end)

    assert {:error, {{:http_status, 404}, url}} =
             Candles.fetch("BTCBRL", ~D[2026-01-01], ~D[2026-02-01])

    assert url =~ "/data/spot/monthly/klines/BTCBRL/1m/BTCBRL-1m-2026-02.zip"
  end

  test "fetch/3 returns an error when nobody answers" do
    # Without FakeBinance the address in config/test.exs has no server.
    assert {:error, {:econnrefused, _url}} =
             Candles.fetch("BTCBRL", ~D[2026-01-01], ~D[2026-01-01])
  end

  test "to_decimal/1 and from_decimal/1 convert the prices" do
    assert Decimal.equal?(Candles.to_decimal(48_205_010_000_000), "482050.1")
    assert Candles.from_decimal(Decimal.new("482050.1")) == 48_205_010_000_000
    # The whole prices below 0.000000015 are 0 and 1, which are the ones below 2.
    assert Candles.from_decimal(Decimal.new("0.000000015")) == 2
  end
end
