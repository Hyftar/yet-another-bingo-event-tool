defmodule Yabet.Bingo.Submission do
  @moduledoc """
  A screenshot a player sent in through Discord.

  It arrives saying only who it is for. An admin then says which goal it is
  evidence of and approves it, and from that moment it counts.

  Nothing about a decision is final: `:unapprove` and `:reject` both keep the
  team and the goal, so a submission set aside as a duplicate can be approved
  again with one click.

  `team_id` is copied from the participant when the submission arrives rather
  than read through them, so moving a player to another team later does not move
  what they already earned. It is empty for a player who had no team yet, and
  approving requires it.
  """

  use Ash.Resource,
    otp_app: :yabet,
    domain: Yabet.Bingo,
    data_layer: AshPostgres.DataLayer,
    notifiers: [Yabet.Bingo.SubmissionNotifier, Yabet.Bingo.BoardNotifier]

  postgres do
    table "submissions"
    repo Yabet.Repo

    references do
      reference :event, on_delete: :delete
      # No cascade: a participant with submissions should not vanish and take
      # their team's tiles along. Merging moves the submissions first.
      reference :participant, index?: true
      reference :team, on_delete: :nilify, index?: true
      reference :requirement, on_delete: :nilify, index?: true
      reference :reviewed_by, on_delete: :nilify
    end

    custom_indexes do
      index [:event_id, :status]
      index [:screenshot_sha256]
    end
  end

  attributes do
    uuid_primary_key :id

    attribute :status, :atom do
      allow_nil? false
      default :pending
      constraints one_of: [:pending, :approved, :rejected]
      public? true
    end

    attribute :quantity, :integer do
      allow_nil? false
      default 1
      constraints min: 1
      description "How many of the item the screenshot is evidence of."
      public? true
    end

    attribute :note, :string do
      constraints max_length: 500
      description "What the player said it was."
      public? true
    end

    attribute :submitted_at, :utc_datetime_usec do
      allow_nil? false
      default &DateTime.utc_now/0
      public? true
    end

    attribute :sent_by_name, :string do
      description "Who ran the command, when that was not the player it is for."
      public? true
    end

    attribute :screenshot_sha256, :string do
      allow_nil? false
      description "Fingerprint of the image, which is how a repost of the same file is spotted."
      public? true
    end

    attribute :reviewed_at, :utc_datetime_usec, public?: true

    timestamps()
  end

  relationships do
    belongs_to :event, Yabet.Bingo.Event, allow_nil?: false, public?: true
    belongs_to :participant, Yabet.Bingo.Participant, allow_nil?: false, public?: true
    belongs_to :team, Yabet.Bingo.Team, attribute_type: :integer, public?: true
    belongs_to :requirement, Yabet.Bingo.Requirement, public?: true
    belongs_to :reviewed_by, Yabet.Accounts.User, public?: true
    has_one :screenshot, Yabet.Bingo.SubmissionScreenshot
  end

  actions do
    defaults [:read]

    create :submit do
      primary? true
      accept [:event_id, :participant_id, :team_id, :note, :submitted_at, :sent_by_name]

      argument :image, :map do
        allow_nil? false
        description "`%{data: binary, content_type: string}`, from `Yabet.Discord.Screenshot`."
      end

      change {Yabet.Bingo.Changes.StoreScreenshot, []}
    end

    update :reassign do
      description "Points it at a goal again, once a removed one is put back."
      accept [:requirement_id]
    end

    update :approve do
      accept [:team_id, :requirement_id, :quantity]
      require_atomic? false
      validate present([:team_id, :requirement_id])
      validate {Yabet.Bingo.Validations.AssignmentMatchesEvent, []}
      change set_attribute(:status, :approved)
      change set_attribute(:reviewed_at, &DateTime.utc_now/0)
      change relate_actor(:reviewed_by, allow_nil?: true)
    end

    update :unapprove do
      description "Stops it counting and puts it back in the queue, still assigned."
      accept []
      require_atomic? false
      validate attribute_equals(:status, :approved), message: "is not approved"
      change set_attribute(:status, :pending)
      change set_attribute(:reviewed_at, &DateTime.utc_now/0)
      change relate_actor(:reviewed_by, allow_nil?: true)
    end

    update :reject do
      accept []
      require_atomic? false
      change set_attribute(:status, :rejected)
      change set_attribute(:reviewed_at, &DateTime.utc_now/0)
      change relate_actor(:reviewed_by, allow_nil?: true)
    end

    update :reattribute do
      description "Hands it to another participant, when two turn out to be one person."
      accept [:participant_id]
      require_atomic? false
    end

    read :queue do
      argument :status, :atom, constraints: [one_of: [:pending, :approved, :rejected]]
      argument :event_id, :uuid

      filter expr(is_nil(^arg(:status)) or status == ^arg(:status))
      filter expr(is_nil(^arg(:event_id)) or event_id == ^arg(:event_id))
      prepare build(sort: [submitted_at: :asc, id: :asc])
    end

    read :possible_duplicates do
      description """
      Submissions an admin should look at before approving this one: the same
      image, sent by anyone, or one already approved for the same goal and team.
      """

      argument :id, :uuid, allow_nil?: false
      argument :event_id, :uuid, allow_nil?: false
      argument :screenshot_sha256, :string, allow_nil?: false
      argument :team_id, :integer
      argument :requirement_id, :uuid

      filter expr(
               id != ^arg(:id) and event_id == ^arg(:event_id) and
                 (screenshot_sha256 == ^arg(:screenshot_sha256) or
                    (status == :approved and team_id == ^arg(:team_id) and
                       requirement_id == ^arg(:requirement_id)))
             )

      prepare build(sort: [submitted_at: :asc])
    end
  end
end
