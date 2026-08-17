defmodule Yabet.Repo do
  use Ecto.Repo,
    otp_app: :yabet,
    adapter: Ecto.Adapters.Postgres
end
