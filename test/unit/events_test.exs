defmodule Social.EventsTest do
  use ExUnit.Case, async: true

  alias Social.Events

  describe "event structs" do
    test "ChatMessageReceived has expected fields" do
      event = %Events.ChatMessageReceived{
        pubkey_hash: "abc123",
        pseudonym: "SwiftWolf",
        content: "Hello!",
        room: "general",
        timestamp: DateTime.utc_now()
      }

      assert event.pubkey_hash == "abc123"
      assert event.pseudonym == "SwiftWolf"
      assert event.content == "Hello!"
      assert event.room == "general"
      assert event.version == 1
    end

    test "ChatMessageValidated has expected fields" do
      event = %Events.ChatMessageValidated{
        id: "msg123",
        pubkey_hash: "abc123",
        pseudonym: "SwiftWolf",
        content: "Hello!",
        room: "general",
        timestamp: DateTime.utc_now()
      }

      assert event.id == "msg123"
      assert event.version == 1
    end

    test "ChatMessageRejected has reason field" do
      event = %Events.ChatMessageRejected{
        pubkey_hash: "abc123",
        reason: :too_long,
        timestamp: DateTime.utc_now()
      }

      assert event.reason == :too_long
    end

    test "LeaderboardRequested has expected fields" do
      event = %Events.LeaderboardRequested{
        type: :pnl,
        period: :daily,
        limit: 10,
        positions: [],
        timestamp: DateTime.utc_now()
      }

      assert event.type == :pnl
      assert event.period == :daily
      assert event.limit == 10
    end

    test "WhaleAlert has expected fields" do
      event = %Events.WhaleAlert{
        type: :trade,
        pseudonym: "Whale",
        amount_sats: 100_000_000,
        formatted_amount: "1 BTC",
        timestamp: DateTime.utc_now()
      }

      assert event.type == :trade
      assert event.amount_sats == 100_000_000
    end

    test "RektAlert has expected fields" do
      event = %Events.RektAlert{
        pseudonym: "NGMI",
        loss_sats: 500_000,
        market: "BTCUSD",
        side: :long,
        timestamp: DateTime.utc_now()
      }

      assert event.pseudonym == "NGMI"
      assert event.side == :long
    end

    test "UserBlocked has expected fields" do
      event = %Events.UserBlocked{
        blocker_pubkey_hash: "user1",
        blocked_pubkey_hash: "spammer",
        timestamp: DateTime.utc_now()
      }

      assert event.blocker_pubkey_hash == "user1"
      assert event.blocked_pubkey_hash == "spammer"
    end

    test "UserMuted has expires_at field" do
      expires = DateTime.add(DateTime.utc_now(), 3600, :second)

      event = %Events.UserMuted{
        muter_pubkey_hash: "user1",
        muted_pubkey_hash: "annoying",
        expires_at: expires,
        timestamp: DateTime.utc_now()
      }

      assert event.expires_at == expires
    end

    test "UserBannedFromRoom has expected fields" do
      event = %Events.UserBannedFromRoom{
        banned_pubkey_hash: "troll",
        room: "general",
        reason: "Spam",
        expires_at: nil,
        timestamp: DateTime.utc_now()
      }

      assert event.room == "general"
      assert event.reason == "Spam"
    end

    test "PrivacyModeChanged has expected fields" do
      event = %Events.PrivacyModeChanged{
        pubkey_hash: "user1",
        enabled: true,
        timestamp: DateTime.utc_now()
      }

      assert event.enabled == true
    end

    test "FeedEntryCreated has metadata field" do
      event = %Events.FeedEntryCreated{
        id: "entry1",
        type: :rekt,
        pseudonym: "NGMI",
        content: "NGMI got REKT!",
        metadata: %{market: "BTCUSD", loss_sats: 500_000},
        timestamp: DateTime.utc_now()
      }

      assert event.metadata.market == "BTCUSD"
    end

    test "NotificationSettingsUpdated has settings field" do
      event = %Events.NotificationSettingsUpdated{
        pubkey_hash: "user1",
        settings: %{mentions: true, whale_alerts: false},
        timestamp: DateTime.utc_now()
      }

      assert event.settings.mentions == true
      assert event.settings.whale_alerts == false
    end

    test "RoomCreated has is_public field" do
      event = %Events.RoomCreated{
        room_id: "room1",
        name: "Trading",
        created_by: "admin",
        is_public: true,
        timestamp: DateTime.utc_now()
      }

      assert event.is_public == true
    end
  end

  describe "version defaults" do
    test "all events default to version 1" do
      events = [
        %Events.ChatMessageReceived{
          pubkey_hash: "a",
          pseudonym: "b",
          content: "c",
          room: "d",
          timestamp: DateTime.utc_now()
        },
        %Events.ChatMessageValidated{
          id: "1",
          pubkey_hash: "a",
          pseudonym: "b",
          content: "c",
          room: "d",
          timestamp: DateTime.utc_now()
        },
        %Events.LeaderboardRequested{
          type: :pnl,
          period: :daily,
          limit: 10,
          positions: [],
          timestamp: DateTime.utc_now()
        },
        %Events.WhaleAlert{
          type: :trade,
          pseudonym: "a",
          amount_sats: 100,
          formatted_amount: "100",
          timestamp: DateTime.utc_now()
        },
        %Events.PrivacyModeChanged{pubkey_hash: "a", enabled: true, timestamp: DateTime.utc_now()}
      ]

      for event <- events do
        assert event.version == 1
      end
    end
  end
end
