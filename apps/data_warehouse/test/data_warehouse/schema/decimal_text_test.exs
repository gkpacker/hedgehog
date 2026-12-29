defmodule DataWarehouse.Schema.DecimalTextTest do
  use ExUnit.Case, async: true

  alias DataWarehouse.Schema.DecimalText

  test "keeps the digits that the exchange sent" do
    for text <- ["48589.13000000", "0.00000001", "9000", "0"] do
      assert {:ok, %Decimal{} = number} = DecimalText.load(text)
      assert DecimalText.dump(number) == {:ok, text}
    end
  end

  test "writes numbers without an exponent" do
    assert DecimalText.dump(Decimal.new("1E-7")) == {:ok, "0.0000001"}
    assert DecimalText.dump(Decimal.new("4.8E+4")) == {:ok, "48000"}
  end

  test "refuses what is not a number" do
    assert DecimalText.load("BTCUSDT") == :error
    assert DecimalText.dump("48589.13") == :error
  end
end
