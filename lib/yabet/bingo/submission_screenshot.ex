defmodule Yabet.Bingo.SubmissionScreenshot do
  @moduledoc """
  The image behind a submission.

  Copied out of Discord when it is submitted, because Discord's attachment links
  are signed and stop working within a day. Kept in Postgres because the app has
  no volume or object store of its own, which also means a database backup is a
  complete backup.

  Its own table so that listing submissions never reads image bytes.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Bingo,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "submission_screenshots"
    repo Yabet.Repo

    references do
      reference :submission, on_delete: :delete
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :data, :binary, allow_nil?: false
    attribute :content_type, :string, allow_nil?: false, public?: true
    create_timestamp :inserted_at
  end

  relationships do
    belongs_to :submission, Yabet.Bingo.Submission, allow_nil?: false, public?: true
  end

  identities do
    identity :unique_submission, [:submission_id]
  end

  actions do
    defaults [:read, create: [:submission_id, :data, :content_type]]

    read :for_submission do
      argument :submission_id, :uuid, allow_nil?: false
      get? true
      filter expr(submission_id == ^arg(:submission_id))
    end
  end
end
