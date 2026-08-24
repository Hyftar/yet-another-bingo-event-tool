defmodule Yabet.Accounts.InvitationTest do
  use Yabet.DataCase, async: true

  alias Yabet.Accounts

  import Yabet.AccountsFixtures

  setup do
    %{admin: bootstrap_admin()}
  end

  describe "issuing" do
    test "returns the raw token once, and stores only its hash", %{admin: admin} do
      {invitation, token} = invitation(admin)

      assert is_binary(token)
      # 32 random bytes, base64url without padding.
      assert String.length(token) == 43
      refute invitation.token_hash == token
      assert invitation.token_hash == Accounts.Invitation.hash_token(token)
    end

    test "records who issued it", %{admin: admin} do
      {invitation, _token} = invitation(admin)

      assert invitation.created_by_id == admin.id
    end

    test "expires in seven days by default", %{admin: admin} do
      {invitation, _token} = invitation(admin)

      days = DateTime.diff(invitation.expires_at, DateTime.utc_now(), :day)
      assert days in [6, 7]
    end

    test "requires an admin", %{admin: _admin} do
      assert {:error, %Ash.Error.Forbidden{}} = Accounts.issue_invitation(%{}, actor: nil)
    end
  end

  describe "looking up by token" do
    test "finds it from the raw token", %{admin: admin} do
      {invitation, token} = invitation(admin)

      assert {:ok, found} = Accounts.invitation_by_token(token, authorize?: false)
      assert found.id == invitation.id
    end

    test "returns nil for a token nobody issued", %{admin: _admin} do
      assert {:ok, nil} = Accounts.invitation_by_token("not a real token", authorize?: false)
    end
  end

  describe "redeeming" do
    test "creates the account and marks the invitation used", %{admin: admin} do
      {invitation, token} = invitation(admin)

      assert {:ok, user} =
               Accounts.accept_invitation(
                 %{
                   username: "newbie",
                   invitation_token: token,
                   password: "a long enough password",
                   password_confirmation: "a long enough password"
                 },
                 authorize?: false
               )

      assert to_string(user.username) == "newbie"

      assert {:ok, reloaded} = Accounts.get_invitation(invitation.id, actor: admin)
      assert reloaded.accepted_at
      assert reloaded.accepted_by_id == user.id
    end

    test "works exactly once", %{admin: admin} do
      {_invitation, token} = invitation(admin)

      attrs = fn username ->
        %{
          username: username,
          invitation_token: token,
          password: "a long enough password",
          password_confirmation: "a long enough password"
        }
      end

      assert {:ok, _} = Accounts.accept_invitation(attrs.("first"), authorize?: false)

      # The redemption is an `UPDATE ... WHERE accepted_at IS NULL`, so the second
      # attempt matches no row. An action `filter` here would not have caught it.
      assert {:error, %Ash.Error.Invalid{}} =
               Accounts.accept_invitation(attrs.("second"), authorize?: false)

      assert Accounts.admin_count() == 2
    end

    test "an expired invitation is refused", %{admin: admin} do
      {invitation, token} = invitation(admin)

      # Backdate it rather than wait a week.
      Yabet.Repo.query!("UPDATE invitations SET expires_at = $1 WHERE id = $2", [
        DateTime.add(DateTime.utc_now(), -1, :hour),
        Ecto.UUID.dump!(invitation.id)
      ])

      assert {:error, %Ash.Error.Invalid{}} =
               Accounts.accept_invitation(
                 %{
                   username: "toolate",
                   invitation_token: token,
                   password: "a long enough password",
                   password_confirmation: "a long enough password"
                 },
                 authorize?: false
               )

      assert Accounts.admin_count() == 1
    end

    test "a made-up token is refused", %{admin: _admin} do
      assert {:error, %Ash.Error.Invalid{}} =
               Accounts.accept_invitation(
                 %{
                   username: "chancer",
                   invitation_token: "invented",
                   password: "a long enough password",
                   password_confirmation: "a long enough password"
                 },
                 authorize?: false
               )

      assert Accounts.admin_count() == 1
    end

    test "a rejected attempt leaves the invitation usable", %{admin: admin} do
      {_invitation, token} = invitation(admin)

      # Too short. The redemption happens before the insert, so this has to roll
      # back with it or the link would be burned by a typo.
      assert {:error, %Ash.Error.Invalid{}} =
               Accounts.accept_invitation(
                 %{
                   username: "careless",
                   invitation_token: token,
                   password: "short",
                   password_confirmation: "short"
                 },
                 authorize?: false
               )

      assert {:ok, _user} =
               Accounts.accept_invitation(
                 %{
                   username: "careless",
                   invitation_token: token,
                   password: "a long enough password",
                   password_confirmation: "a long enough password"
                 },
                 authorize?: false
               )
    end

    test "a taken username is refused, and the invitation survives", %{admin: admin} do
      {_invitation, token} = invitation(admin)

      attrs = %{
        username: "root",
        invitation_token: token,
        password: "a long enough password",
        password_confirmation: "a long enough password"
      }

      assert {:error, %Ash.Error.Invalid{}} = Accounts.accept_invitation(attrs, authorize?: false)

      assert {:ok, _} =
               Accounts.accept_invitation(%{attrs | username: "free"}, authorize?: false)
    end

    test "a mismatched confirmation is refused", %{admin: admin} do
      {_invitation, token} = invitation(admin)

      assert {:error, %Ash.Error.Invalid{}} =
               Accounts.accept_invitation(
                 %{
                   username: "typo",
                   invitation_token: token,
                   password: "a long enough password",
                   password_confirmation: "a different password"
                 },
                 authorize?: false
               )
    end
  end

  describe "pending" do
    test "lists only invitations that could still be used", %{admin: admin} do
      {_open, _token} = invitation(admin, %{note: "still open"})
      {_used, used_token} = invitation(admin, %{note: "will be used"})

      {:ok, _} =
        Accounts.accept_invitation(
          %{
            username: "taken",
            invitation_token: used_token,
            password: "a long enough password",
            password_confirmation: "a long enough password"
          },
          authorize?: false
        )

      assert {:ok, pending} = Accounts.list_pending_invitations(actor: admin)
      assert Enum.map(pending, & &1.note) == ["still open"]
    end

    test "shows nothing without an admin" do
      # Ash filters unauthorized reads rather than refusing them, so this comes
      # back empty rather than forbidden. The effect that matters is the same:
      # nothing reaches a caller with no actor. Writes do error -- see the
      # issuing tests.
      assert {:ok, []} = Accounts.list_pending_invitations(actor: nil)
    end
  end
end
