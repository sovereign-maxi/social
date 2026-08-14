defmodule Social.ModerationTest do
  use ExUnit.Case, async: true

  alias Social.Events.{
    UserBannedFromRoom,
    UserBlocked,
    UserMuted,
    UserUnblocked
  }

  alias Social.Moderation
  alias Social.Test.Factories

  describe "block/2" do
    test "blocks a user" do
      event =
        Factories.block_user_requested(%{
          blocker_pubkey_hash: "user1",
          blocked_pubkey_hash: "spammer"
        })

      {:ok, [blocked]} = Moderation.block(event)

      assert %UserBlocked{} = blocked
      assert blocked.blocker_pubkey_hash == "user1"
      assert blocked.blocked_pubkey_hash == "spammer"
    end

    test "returns empty list when already blocked (idempotent)" do
      event = Factories.block_user_requested()

      {:ok, []} = Moderation.block(event, %{is_already_blocked: true})
    end
  end

  describe "unblock/2" do
    test "unblocks a user" do
      event =
        Factories.unblock_user_requested(%{
          blocker_pubkey_hash: "user1",
          blocked_pubkey_hash: "friend"
        })

      {:ok, [unblocked]} = Moderation.unblock(event, %{is_blocked: true})

      assert %UserUnblocked{} = unblocked
      assert unblocked.blocker_pubkey_hash == "user1"
      assert unblocked.blocked_pubkey_hash == "friend"
    end

    test "returns empty list when not blocked" do
      event = Factories.unblock_user_requested()

      {:ok, []} = Moderation.unblock(event, %{is_blocked: false})
    end
  end

  describe "mute/1" do
    test "mutes a user with duration" do
      now = DateTime.utc_now()

      event =
        Factories.mute_user_requested(%{
          muter_pubkey_hash: "user1",
          muted_pubkey_hash: "annoying",
          duration_seconds: 3600,
          timestamp: now
        })

      {:ok, [muted]} = Moderation.mute(event)

      assert %UserMuted{} = muted
      assert muted.muter_pubkey_hash == "user1"
      assert muted.muted_pubkey_hash == "annoying"
      assert muted.expires_at != nil
      assert DateTime.diff(muted.expires_at, now, :second) == 3600
    end

    test "mutes a user permanently" do
      event = Factories.mute_user_requested(%{duration_seconds: nil})

      {:ok, [muted]} = Moderation.mute(event)

      assert muted.expires_at == nil
    end

    test "a future-dated event timestamp cannot stretch the mute" do
      now = DateTime.utc_now()
      future = DateTime.add(now, 86_400, :second)

      event =
        Factories.mute_user_requested(%{
          duration_seconds: 3600,
          timestamp: future
        })

      {:ok, [muted]} = Moderation.mute(event)

      # Clamped to now + duration — never future + duration.
      assert DateTime.diff(muted.expires_at, now, :second) <= 3600
    end
  end

  describe "ban_from_room/2" do
    test "bans user when admin" do
      now = DateTime.utc_now()

      event =
        Factories.room_ban_requested(%{
          banned_pubkey_hash: "troll",
          room: "general",
          reason: "Spam",
          duration_seconds: 86_400,
          timestamp: now
        })

      {:ok, [banned]} = Moderation.ban_from_room(event, %{is_admin: true})

      assert %UserBannedFromRoom{} = banned
      assert banned.banned_pubkey_hash == "troll"
      assert banned.room == "general"
      assert banned.reason == "Spam"
      assert DateTime.diff(banned.expires_at, now, :second) == 86_400
    end

    test "bans user permanently" do
      event = Factories.room_ban_requested(%{duration_seconds: nil})

      {:ok, [banned]} = Moderation.ban_from_room(event, %{is_admin: true})

      assert banned.expires_at == nil
    end

    test "rejects ban when not admin" do
      event = Factories.room_ban_requested()

      assert {:error, :not_admin, []} = Moderation.ban_from_room(event, %{is_admin: false})
    end

    test "rejects ban when context missing is_admin" do
      event = Factories.room_ban_requested()

      assert {:error, :not_admin, []} = Moderation.ban_from_room(event, %{})
    end
  end

  describe "visibility/3" do
    test "returns visible for normal user" do
      context = %{blocked: MapSet.new(), muted: %{}}

      assert Moderation.visibility("viewer", "author", context) == :visible
    end

    test "returns blocked for blocked user" do
      context = %{blocked: MapSet.new(["spammer"]), muted: %{}}

      assert Moderation.visibility("viewer", "spammer", context) == :blocked
    end

    test "returns muted for muted user with active mute" do
      future = DateTime.add(DateTime.utc_now(), 3600, :second)
      context = %{blocked: MapSet.new(), muted: %{"annoying" => future}}

      assert Moderation.visibility("viewer", "annoying", context) == :muted
    end

    test "returns visible for muted user with expired mute" do
      past = DateTime.add(DateTime.utc_now(), -3600, :second)
      context = %{blocked: MapSet.new(), muted: %{"annoying" => past}}

      assert Moderation.visibility("viewer", "annoying", context) == :visible
    end

    test "returns muted for permanent mute" do
      context = %{blocked: MapSet.new(), muted: %{"annoying" => nil}}

      assert Moderation.visibility("viewer", "annoying", context) == :muted
    end
  end

  describe "muted_and_active?/2" do
    test "returns false when not muted" do
      assert Moderation.muted_and_active?(%{}, "user1") == false
    end

    test "returns true for permanent mute" do
      muted = %{"user1" => nil}
      assert Moderation.muted_and_active?(muted, "user1") == true
    end

    test "returns true for active mute" do
      future = DateTime.add(DateTime.utc_now(), 3600, :second)
      muted = %{"user1" => future}
      assert Moderation.muted_and_active?(muted, "user1") == true
    end

    test "returns false for expired mute" do
      past = DateTime.add(DateTime.utc_now(), -3600, :second)
      muted = %{"user1" => past}
      assert Moderation.muted_and_active?(muted, "user1") == false
    end
  end

  describe "filter_visible/3" do
    test "filters out blocked users" do
      messages = [
        %{author_pubkey_hash: "friend", content: "hi"},
        %{author_pubkey_hash: "spammer", content: "buy this"}
      ]

      context = %{blocked: MapSet.new(["spammer"]), muted: %{}}

      visible = Moderation.filter_visible(messages, "viewer", context)

      assert length(visible) == 1
      assert hd(visible).author_pubkey_hash == "friend"
    end

    test "filters out muted users" do
      messages = [
        %{author_pubkey_hash: "friend", content: "hi"},
        %{author_pubkey_hash: "annoying", content: "spam"}
      ]

      future = DateTime.add(DateTime.utc_now(), 3600, :second)
      context = %{blocked: MapSet.new(), muted: %{"annoying" => future}}

      visible = Moderation.filter_visible(messages, "viewer", context)

      assert length(visible) == 1
    end

    test "handles pubkey_hash field" do
      messages = [
        %{pubkey_hash: "friend", content: "hi"},
        %{pubkey_hash: "spammer", content: "spam"}
      ]

      context = %{blocked: MapSet.new(["spammer"]), muted: %{}}

      visible = Moderation.filter_visible(messages, "viewer", context)

      assert length(visible) == 1
    end
  end
end
