defmodule Yabet.Vault do
  @moduledoc """
  Encrypts what the database must not hold in the clear, with AES-256-GCM.

  Resources use it through `AshCloak`, as `Yabet.Bingo.Event` does. The key is fixed in
  development and test, and is `CLOAK_KEY` in production. It is not in the database, so a
  copy of that alone gives nothing away, and what was saved with a key that is since lost
  has to be entered again.
  """

  use Cloak.Vault, otp_app: :yabet
end
