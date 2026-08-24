defmodule Yabet.Accounts.Token do
  @moduledoc """
  Stores the tokens `AshAuthentication` issues for admin sessions.

  Present so tokens can be revoked. Without it a signed token stays valid until
  it expires, which means signing out or deleting an account would not actually
  end an active session.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Accounts,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshAuthentication.TokenResource],
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table "tokens"
    repo Yabet.Repo
  end

  token do
    domain Yabet.Accounts
  end

  policies do
    bypass AshAuthentication.Checks.AshAuthenticationInteraction do
      description "AshAuthentication manages this table itself; nothing else touches it."
      authorize_if always()
    end
  end
end
