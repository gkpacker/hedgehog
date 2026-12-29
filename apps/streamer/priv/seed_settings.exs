# Adds a row, turned off, for each symbol that the exchange has and the table does not.
{:ok, symbols} = Core.Exchange.Binance.fetch_symbols()

IO.puts("Added streaming settings for #{Streamer.Settings.add_missing(symbols)} symbols")
