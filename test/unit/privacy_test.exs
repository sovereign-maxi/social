defmodule Social.PrivacyTest do
  use ExUnit.Case, async: true

  alias Social.Events.PrivacyModeChanged
  alias Social.Privacy
  alias Social.Test.Factories

  describe "set_privacy_mode/1" do
    test "enables privacy mode" do
      event =
        Factories.privacy_mode_requested(%{
          pubkey_hash: "user1",
          enabled: true
        })

      {:ok, [changed]} = Privacy.set_privacy_mode(event)

      assert %PrivacyModeChanged{} = changed
      assert changed.pubkey_hash == "user1"
      assert changed.enabled == true
    end

    test "disables privacy mode" do
      event =
        Factories.privacy_mode_requested(%{
          pubkey_hash: "user1",
          enabled: false
        })

      {:ok, [changed]} = Privacy.set_privacy_mode(event)

      assert changed.enabled == false
    end
  end

  describe "public?/2" do
    test "returns true when privacy mode not set" do
      context = %{privacy_settings: %{}}

      assert Privacy.public?("user1", context) == true
    end

    test "returns true when privacy mode disabled" do
      context = %{privacy_settings: %{"user1" => false}}

      assert Privacy.public?("user1", context) == true
    end

    test "returns false when privacy mode enabled" do
      context = %{privacy_settings: %{"user1" => true}}

      assert Privacy.public?("user1", context) == false
    end

    test "returns true when context missing privacy_settings" do
      assert Privacy.public?("user1", %{}) == true
    end
  end

  describe "filter_public/2" do
    test "filters out private users" do
      entries = [
        %{pubkey_hash: "public_user", pnl_sats: 5000},
        %{pubkey_hash: "private_user", pnl_sats: 10_000}
      ]

      context = %{privacy_settings: %{"private_user" => true}}

      filtered = Privacy.filter_public(entries, context)

      assert length(filtered) == 1
      assert hd(filtered).pubkey_hash == "public_user"
    end

    test "excludes entries with no identity (fail closed)" do
      entries = [
        %{pubkey_hash: "public_user", pnl_sats: 5000},
        %{pnl_sats: 9_999, note: "no identity key"}
      ]

      filtered = Privacy.filter_public(entries, %{})

      assert [%{pubkey_hash: "public_user"}] = filtered
    end

    test "handles pubkey field" do
      entries = [
        %{pubkey: "public_user", pnl_sats: 5000},
        %{pubkey: "private_user", pnl_sats: 10_000}
      ]

      context = %{privacy_settings: %{"private_user" => true}}

      filtered = Privacy.filter_public(entries, context)

      assert length(filtered) == 1
      assert hd(filtered).pubkey == "public_user"
    end

    test "returns all entries when no privacy settings" do
      entries = [
        %{pubkey_hash: "user1", pnl_sats: 5000},
        %{pubkey_hash: "user2", pnl_sats: 10_000}
      ]

      filtered = Privacy.filter_public(entries, %{})

      assert length(filtered) == 2
    end

    test "returns empty list when all users private" do
      entries = [
        %{pubkey_hash: "user1", pnl_sats: 5000},
        %{pubkey_hash: "user2", pnl_sats: 10_000}
      ]

      context = %{privacy_settings: %{"user1" => true, "user2" => true}}

      filtered = Privacy.filter_public(entries, context)

      assert filtered == []
    end
  end

  describe "can_view_activity?/3" do
    test "user can view their own activity" do
      context = %{privacy_settings: %{"user1" => true}}

      assert Privacy.can_view_activity?("user1", "user1", context) == true
    end

    test "user can view public activity" do
      context = %{privacy_settings: %{}}

      assert Privacy.can_view_activity?("viewer", "user1", context) == true
    end

    test "user cannot view private activity of others" do
      context = %{privacy_settings: %{"private_user" => true}}

      assert Privacy.can_view_activity?("viewer", "private_user", context) == false
    end

    test "private user can view own activity" do
      context = %{privacy_settings: %{"private_user" => true}}

      assert Privacy.can_view_activity?("private_user", "private_user", context) == true
    end
  end
end
