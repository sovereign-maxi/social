defmodule Social.NotificationsTest do
  use ExUnit.Case, async: true

  alias Social.Events.{ChatMessageValidated, FeedEntryCreated, WhaleAlert}
  alias Social.Notifications

  describe "should_notify?/2 for chat mentions" do
    test "notifies mentioned users" do
      event = %ChatMessageValidated{
        id: "msg1",
        pubkey_hash: "sender",
        pseudonym: "SwiftWolf",
        content: "Hey @CoolTrader check this out!",
        room: "general",
        timestamp: DateTime.utc_now()
      }

      context = %{
        user_settings: %{"trader1" => %{mentions: true}},
        resolve_mention: fn
          "CoolTrader" -> "trader1"
          _ -> nil
        end
      }

      {:notify_multiple, [notification]} = Notifications.should_notify?(event, context)

      assert notification.pubkey_hash == "trader1"
      assert notification.type == :mention
      assert notification.title == "SwiftWolf mentioned you"
      assert String.contains?(notification.body, "@CoolTrader")
    end

    test "skips when mentions disabled" do
      event = %ChatMessageValidated{
        id: "msg1",
        pubkey_hash: "sender",
        pseudonym: "SwiftWolf",
        content: "Hey @CoolTrader!",
        room: "general",
        timestamp: DateTime.utc_now()
      }

      context = %{
        user_settings: %{"trader1" => %{mentions: false}},
        resolve_mention: fn "CoolTrader" -> "trader1" end
      }

      assert :skip = Notifications.should_notify?(event, context)
    end

    test "handles multiple mentions" do
      event = %ChatMessageValidated{
        id: "msg1",
        pubkey_hash: "sender",
        pseudonym: "SwiftWolf",
        content: "Hey @Alice and @Bob!",
        room: "general",
        timestamp: DateTime.utc_now()
      }

      context = %{
        user_settings: %{
          "alice1" => %{mentions: true},
          "bob1" => %{mentions: true}
        },
        resolve_mention: fn
          "Alice" -> "alice1"
          "Bob" -> "bob1"
          _ -> nil
        end
      }

      {:notify_multiple, notifications} = Notifications.should_notify?(event, context)

      assert length(notifications) == 2
      pubkeys = Enum.map(notifications, & &1.pubkey_hash)
      assert "alice1" in pubkeys
      assert "bob1" in pubkeys
    end

    test "skips when no mentions" do
      event = %ChatMessageValidated{
        id: "msg1",
        pubkey_hash: "sender",
        pseudonym: "SwiftWolf",
        content: "Hello everyone!",
        room: "general",
        timestamp: DateTime.utc_now()
      }

      assert :skip = Notifications.should_notify?(event, %{})
    end

    test "skips when mentioned user not found" do
      event = %ChatMessageValidated{
        id: "msg1",
        pubkey_hash: "sender",
        pseudonym: "SwiftWolf",
        content: "Hey @Unknown!",
        room: "general",
        timestamp: DateTime.utc_now()
      }

      context = %{
        resolve_mention: fn _ -> nil end
      }

      assert :skip = Notifications.should_notify?(event, context)
    end
  end

  describe "should_notify?/2 for rekt alerts" do
    test "notifies user when rekt_alerts enabled" do
      event = %FeedEntryCreated{
        id: "entry1",
        type: :rekt,
        pseudonym: "NGMI",
        content: "NGMI got REKT!",
        metadata: %{pubkey_hash: "user1", market: "BTCUSD", side: :long},
        timestamp: DateTime.utc_now()
      }

      context = %{
        user_settings: %{"user1" => %{rekt_alerts: true}}
      }

      {:notify, notification} = Notifications.should_notify?(event, context)

      assert notification.pubkey_hash == "user1"
      assert notification.type == :rekt
      assert notification.title == "Position Liquidated"
      assert String.contains?(notification.body, "BTCUSD")
    end

    test "skips when rekt_alerts disabled" do
      event = %FeedEntryCreated{
        id: "entry1",
        type: :rekt,
        pseudonym: "NGMI",
        content: "NGMI got REKT!",
        metadata: %{pubkey_hash: "user1"},
        timestamp: DateTime.utc_now()
      }

      context = %{
        user_settings: %{"user1" => %{rekt_alerts: false}}
      }

      assert :skip = Notifications.should_notify?(event, context)
    end

    test "notifies via context recipient when the entry carries no pubkey_hash" do
      # Feed entries built by Social.Feed never carry pubkey_hash —
      # the direct-notification recipient arrives via context.
      event = %FeedEntryCreated{
        id: "entry1",
        type: :rekt,
        pseudonym: "NGMI",
        content: "NGMI got REKT!",
        metadata: %{market: "BTCUSD", side: :long},
        timestamp: DateTime.utc_now()
      }

      context = %{
        recipient_pubkey_hash: "user1",
        user_settings: %{"user1" => %{rekt_alerts: true}}
      }

      {:notify, notification} = Notifications.should_notify?(event, context)

      assert notification.pubkey_hash == "user1"
      assert notification.type == :rekt
    end

    test "skips when no recipient is available at all" do
      event = %FeedEntryCreated{
        id: "entry1",
        type: :rekt,
        pseudonym: "NGMI",
        content: "NGMI got REKT!",
        metadata: %{market: "BTCUSD"},
        timestamp: DateTime.utc_now()
      }

      assert :skip = Notifications.should_notify?(event, %{})
    end
  end

  describe "should_notify?/2 for bet settlements" do
    test "notifies winner when settlement_alerts enabled" do
      event = %FeedEntryCreated{
        id: "entry1",
        type: :bet_settled,
        pseudonym: "Winner",
        content: "Winner won 50k sats",
        metadata: %{pubkey_hash: "user1", won: true, pnl_sats: 50_000},
        timestamp: DateTime.utc_now()
      }

      context = %{
        user_settings: %{"user1" => %{settlement_alerts: true}}
      }

      {:notify, notification} = Notifications.should_notify?(event, context)

      assert notification.type == :settlement
      assert String.contains?(notification.body, "won")
    end

    test "notifies loser when settlement_alerts enabled" do
      event = %FeedEntryCreated{
        id: "entry1",
        type: :bet_settled,
        pseudonym: "Loser",
        content: "Loser lost 50k sats",
        metadata: %{pubkey_hash: "user1", won: false, pnl_sats: -50_000},
        timestamp: DateTime.utc_now()
      }

      context = %{
        user_settings: %{"user1" => %{settlement_alerts: true}}
      }

      {:notify, notification} = Notifications.should_notify?(event, context)

      assert String.contains?(notification.body, "lost")
    end

    test "sub-1000-sats settlement renders the raw amount" do
      event = %FeedEntryCreated{
        id: "entry1",
        type: :bet_settled,
        pseudonym: "Winner",
        content: "Winner won 500 sats",
        metadata: %{pubkey_hash: "user1", won: true, pnl_sats: 500},
        timestamp: DateTime.utc_now()
      }

      {:notify, notification} = Notifications.should_notify?(event, %{})

      assert notification.body == "You won 500 sats"
    end
  end

  describe "should_notify?/2 for whale alerts" do
    test "notifies subscribers" do
      event = %WhaleAlert{
        type: :trade,
        pseudonym: "Whale",
        amount_sats: 100_000_000,
        formatted_amount: "1 BTC",
        timestamp: DateTime.utc_now()
      }

      context = %{
        user_settings: %{
          "subscriber1" => %{whale_alerts: true},
          "subscriber2" => %{whale_alerts: true},
          "non_subscriber" => %{whale_alerts: false}
        }
      }

      {:notify_multiple, notifications} = Notifications.should_notify?(event, context)

      assert length(notifications) == 2
      pubkeys = Enum.map(notifications, & &1.pubkey_hash)
      assert "subscriber1" in pubkeys
      assert "subscriber2" in pubkeys
      refute "non_subscriber" in pubkeys
    end

    test "skips when no subscribers" do
      event = %WhaleAlert{
        type: :trade,
        pseudonym: "Whale",
        amount_sats: 100_000_000,
        formatted_amount: "1 BTC",
        timestamp: DateTime.utc_now()
      }

      context = %{
        user_settings: %{
          "user1" => %{whale_alerts: false}
        }
      }

      assert :skip = Notifications.should_notify?(event, context)
    end
  end

  describe "should_notify?/2 for unknown events" do
    test "skips unknown events" do
      event = %{__struct__: SomeUnknownEvent, data: "test"}

      assert :skip = Notifications.should_notify?(event, %{})
    end
  end

  describe "extract_mentions/1" do
    test "extracts single mention" do
      assert Notifications.extract_mentions("Hey @alice!") == ["alice"]
    end

    test "extracts multiple mentions" do
      result = Notifications.extract_mentions("Hey @alice and @bob!")
      assert "alice" in result
      assert "bob" in result
    end

    test "deduplicates mentions" do
      result = Notifications.extract_mentions("@alice @alice @alice")
      assert result == ["alice"]
    end

    test "handles usernames with underscores and numbers" do
      result = Notifications.extract_mentions("@cool_trader_123")
      assert result == ["cool_trader_123"]
    end

    test "returns empty list when no mentions" do
      assert Notifications.extract_mentions("Hello world!") == []
    end
  end

  describe "notification_enabled?/3" do
    test "returns true by default" do
      context = %{user_settings: %{}}

      assert Notifications.notification_enabled?("user1", :mentions, context) == true
    end

    test "returns false when explicitly disabled" do
      context = %{user_settings: %{"user1" => %{mentions: false}}}

      assert Notifications.notification_enabled?("user1", :mentions, context) == false
    end

    test "returns true when explicitly enabled" do
      context = %{user_settings: %{"user1" => %{mentions: true}}}

      assert Notifications.notification_enabled?("user1", :mentions, context) == true
    end
  end

  describe "get_whale_alert_subscribers/1" do
    test "returns users with whale_alerts enabled" do
      context = %{
        user_settings: %{
          "sub1" => %{whale_alerts: true},
          "sub2" => %{whale_alerts: true},
          "non_sub" => %{whale_alerts: false},
          "default" => %{}
        }
      }

      subscribers = Notifications.get_whale_alert_subscribers(context)

      assert length(subscribers) == 2
      assert "sub1" in subscribers
      assert "sub2" in subscribers
    end

    test "returns empty list when no subscribers" do
      context = %{user_settings: %{}}

      assert Notifications.get_whale_alert_subscribers(context) == []
    end
  end
end
