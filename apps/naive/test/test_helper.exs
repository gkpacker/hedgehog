Mox.defmock(Naive.ExchangeMock, for: Core.Exchange)

ExUnit.start(capture_log: true, assert_receive_timeout: 5_000)
Ecto.Adapters.SQL.Sandbox.mode(Naive.Repo, :manual)
