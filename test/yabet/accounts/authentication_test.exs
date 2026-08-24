defmodule Yabet.Accounts.AuthenticationTest do
  use Yabet.DataCase, async: true

  alias Yabet.Accounts

  import Yabet.AccountsFixtures

  describe "signing in" do
    test "succeeds with the right username and password" do
      admin = bootstrap_admin()

      assert {:ok, signed_in} = Accounts.sign_in("root", valid_password())
      assert signed_in.id == admin.id
    end

    test "issues a session token, which is what the session actually stores" do
      bootstrap_admin()

      assert {:ok, signed_in} = Accounts.sign_in("root", valid_password())
      assert is_binary(signed_in.__metadata__.token)
    end

    test "the username is case-insensitive" do
      bootstrap_admin(%{username: "root"})

      # citext, not lowercasing on the way in: ash_authentication builds the
      # sign-in query itself, so there is no hook to normalize the argument.
      assert {:ok, _} = Accounts.sign_in("ROOT", valid_password())
      assert {:ok, _} = Accounts.sign_in("Root", valid_password())
    end

    test "refuses a wrong password" do
      bootstrap_admin()

      assert {:error, _} = Accounts.sign_in("root", "not the password")
    end

    test "refuses an unknown username" do
      bootstrap_admin()

      assert {:error, _} = Accounts.sign_in("nobody", valid_password())
    end

    test "refuses non-string credentials without raising" do
      bootstrap_admin()

      assert {:error, :invalid_credentials} = Accounts.sign_in(nil, valid_password())
    end
  end

  describe "there is no email" do
    test "the resource has no email attribute, and no reset or confirm actions" do
      # The app sends no mail, so anything email-shaped would be dead weight that
      # looks usable. Asserted so it stays that way.
      attributes = Accounts.User |> Ash.Resource.Info.attributes() |> Enum.map(& &1.name)
      refute :email in attributes

      actions = Accounts.User |> Ash.Resource.Info.actions() |> Enum.map(& &1.name)
      refute :request_password_reset_with_password in actions
      refute :password_reset_with_password in actions
      refute :confirm in actions
    end

    test "there is no public registration action" do
      # Invite-only: `registration_enabled? false` means the strategy generates no
      # register action, so there is nothing a register page could call.
      actions = Accounts.User |> Ash.Resource.Info.actions() |> Enum.map(& &1.name)
      refute :register_with_password in actions
    end
  end

  describe "bootstrap_admin" do
    test "creates the first admin even with a password that breaks the length rule" do
      # The seed credential is deliberately "admin"/"admin".
      assert {:ok, admin} =
               Accounts.bootstrap_admin(%{username: "admin", password: "admin"},
                 authorize?: false
               )

      assert to_string(admin.username) == "admin"
      assert {:ok, _} = Accounts.sign_in("admin", "admin")
    end

    test "refuses once any admin exists" do
      bootstrap_admin()

      # Otherwise it would be a way to mint an admin with a weak password and no
      # invitation on a live system.
      assert {:error, %Ash.Error.Invalid{}} =
               Accounts.bootstrap_admin(%{username: "second", password: "x"}, authorize?: false)
    end
  end

  describe "changing a password" do
    test "requires the current one" do
      admin = bootstrap_admin()

      assert {:error, %Ash.Error.Invalid{}} =
               Accounts.change_password(
                 admin,
                 %{
                   current_password: "wrong",
                   password: "a new long password",
                   password_confirmation: "a new long password"
                 },
                 actor: admin
               )
    end

    test "replaces it when the current one is right" do
      admin = bootstrap_admin()

      assert {:ok, _} =
               Accounts.change_password(
                 admin,
                 %{
                   current_password: valid_password(),
                   password: "a new long password",
                   password_confirmation: "a new long password"
                 },
                 actor: admin
               )

      assert {:ok, _} = Accounts.sign_in("root", "a new long password")
      assert {:error, _} = Accounts.sign_in("root", valid_password())
    end
  end

  describe "deleting an account" do
    test "an admin can delete their own" do
      root = bootstrap_admin()
      other = invited_admin(root)

      assert :ok = Accounts.delete_account(other, actor: other)
      assert Accounts.admin_count() == 1
    end

    test "the last admin cannot, because nobody could sign in afterwards" do
      root = bootstrap_admin()

      assert {:error, %Ash.Error.Invalid{} = error} =
               Accounts.delete_account(root, actor: root)

      assert Exception.message(error) =~ "only admin account"
      assert Accounts.admin_count() == 1
    end

    test "admins cannot delete each other" do
      root = bootstrap_admin()
      other = invited_admin(root)

      assert {:error, %Ash.Error.Forbidden{}} = Accounts.delete_account(other, actor: root)
    end
  end
end
