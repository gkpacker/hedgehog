defmodule DataWarehouse.Subscriber.DynamicSupervisor do
  @moduledoc "Runs one `DataWarehouse.Subscriber.Worker` for each topic that is on."

  use Core.ServiceSupervisor,
    worker: DataWarehouse.Subscriber.Worker,
    settings: DataWarehouse.SubscriberSettings
end
