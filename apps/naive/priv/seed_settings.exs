# Adds a row, turned off and with the default settings, for each symbol that the
# exchange has and the table does not.
exchange = Application.fetch_env!(:naive, :exchange)
{:ok, symbols} = exchange.fetch_symbols()

IO.puts("Added trading settings for #{Naive.Settings.add_missing(symbols)} symbols")
