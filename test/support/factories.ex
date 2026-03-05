defmodule Social.Test.Factories do
  @moduledoc """
  Test factories for generating Social events.
  """

  alias Social.Events.{
    ActivityOccurred,
    BlockUserRequested,
    ChatMessageDeleteRequested,
    ChatMessageEditRequested,
    ChatMessageReceived,
    FeedEntryRequested,
    LeaderboardRequested,
    MuteUserRequested,
    PrivacyModeRequested,
    RoomBanRequested,
    UnblockUserRequested
  }

  @doc """
  Builds a ChatMessageReceived event with random data.
  """
  def chat_message_received(attrs \\ %{}) do
    %ChatMessageReceived{
      pubkey_hash: Map.get(attrs, :pubkey_hash, Faker.String.base64(16)),
      pseudonym: Map.get(attrs, :pseudonym, Faker.Internet.user_name()),
      content: Map.get(attrs, :content, Faker.Lorem.sentence()),
      room: Map.get(attrs, :room, Enum.random(["general", "trading", "memes"])),
      timestamp: Map.get(attrs, :timestamp, DateTime.utc_now()),
      version: 1
    }
  end

  @doc """
  Builds a ChatMessageEditRequested event.
  """
  def chat_message_edit_requested(attrs \\ %{}) do
    %ChatMessageEditRequested{
      message_id: Map.get(attrs, :message_id, Faker.String.base64(16)),
      pubkey_hash: Map.get(attrs, :pubkey_hash, Faker.String.base64(16)),
      new_content: Map.get(attrs, :new_content, Faker.Lorem.sentence()),
      timestamp: Map.get(attrs, :timestamp, DateTime.utc_now()),
      version: 1
    }
  end

  @doc """
  Builds a ChatMessageDeleteRequested event.
  """
  def chat_message_delete_requested(attrs \\ %{}) do
    %ChatMessageDeleteRequested{
      message_id: Map.get(attrs, :message_id, Faker.String.base64(16)),
      pubkey_hash: Map.get(attrs, :pubkey_hash, Faker.String.base64(16)),
      timestamp: Map.get(attrs, :timestamp, DateTime.utc_now()),
      version: 1
    }
  end

  @doc """
  Builds a FeedEntryRequested event.
  """
  def feed_entry_requested(type, attrs \\ %{}) do
    %FeedEntryRequested{
      type: type,
      data: Map.get(attrs, :data, build_feed_data(type)),
      timestamp: Map.get(attrs, :timestamp, DateTime.utc_now()),
      version: 1
    }
  end

  defp build_feed_data(:bet_placed) do
    %{
      pseudonym: Faker.Internet.user_name(),
      stake_sats: Enum.random([1000, 5000, 10_000, 50_000]),
      direction: Enum.random([:up, :down]),
      market: "BTCUSD",
      strike_price: Decimal.new("100000.00")
    }
  end

  defp build_feed_data(:bet_settled) do
    %{
      pseudonym: Faker.Internet.user_name(),
      market: "BTCUSD",
      won: Enum.random([true, false]),
      pnl_sats: Enum.random([-50_000, -10_000, 10_000, 50_000])
    }
  end

  defp build_feed_data(:trade_filled) do
    %{
      pseudonym: Faker.Internet.user_name(),
      market: "BTCUSD",
      side: Enum.random([:long, :short]),
      size_sats: Enum.random([100_000, 500_000, 1_000_000]),
      price: Decimal.new("100000.00"),
      leverage: Enum.random([1, 2, 5, 10])
    }
  end

  defp build_feed_data(:rekt) do
    %{
      pseudonym: Faker.Internet.user_name(),
      market: "BTCUSD",
      side: Enum.random([:long, :short]),
      loss_sats: Enum.random([100_000, 500_000, 1_000_000]),
      liquidation_price: Decimal.new("95000.00")
    }
  end

  defp build_feed_data(_type) do
    %{pseudonym: Faker.Internet.user_name()}
  end

  @doc """
  Builds a LeaderboardRequested event.
  """
  def leaderboard_requested(type, attrs \\ %{}) do
    %LeaderboardRequested{
      type: type,
      period: Map.get(attrs, :period, :all_time),
      limit: Map.get(attrs, :limit, 10),
      positions: Map.get(attrs, :positions, build_positions(5)),
      timestamp: Map.get(attrs, :timestamp, DateTime.utc_now()),
      version: 1
    }
  end

  @doc """
  Builds a list of random positions for leaderboard testing.
  """
  def build_positions(count) do
    Enum.map(1..count, fn _ ->
      %{
        pseudonym: Faker.Internet.user_name(),
        pnl_sats: Enum.random(-100_000..100_000),
        volume_sats: Enum.random(100_000..10_000_000),
        wins: Enum.random(0..50),
        total_trades: Enum.random(10..100),
        win_streak: Enum.random(0..10),
        updated_at: DateTime.utc_now()
      }
    end)
  end

  @doc """
  Builds an ActivityOccurred event.
  """
  def activity_occurred(type, attrs \\ %{}) do
    %ActivityOccurred{
      type: type,
      pubkey_hash: Map.get(attrs, :pubkey_hash, Faker.String.base64(16)),
      pseudonym: Map.get(attrs, :pseudonym, Faker.Internet.user_name()),
      amount_sats: Map.get(attrs, :amount_sats, Enum.random([1_000_000, 10_000_000, 100_000_000])),
      metadata: Map.get(attrs, :metadata, %{}),
      timestamp: Map.get(attrs, :timestamp, DateTime.utc_now()),
      version: 1
    }
  end

  @doc """
  Builds a BlockUserRequested event.
  """
  def block_user_requested(attrs \\ %{}) do
    %BlockUserRequested{
      blocker_pubkey_hash: Map.get(attrs, :blocker_pubkey_hash, Faker.String.base64(16)),
      blocked_pubkey_hash: Map.get(attrs, :blocked_pubkey_hash, Faker.String.base64(16)),
      timestamp: Map.get(attrs, :timestamp, DateTime.utc_now()),
      version: 1
    }
  end

  @doc """
  Builds an UnblockUserRequested event.
  """
  def unblock_user_requested(attrs \\ %{}) do
    %UnblockUserRequested{
      blocker_pubkey_hash: Map.get(attrs, :blocker_pubkey_hash, Faker.String.base64(16)),
      blocked_pubkey_hash: Map.get(attrs, :blocked_pubkey_hash, Faker.String.base64(16)),
      timestamp: Map.get(attrs, :timestamp, DateTime.utc_now()),
      version: 1
    }
  end

  @doc """
  Builds a MuteUserRequested event.
  """
  def mute_user_requested(attrs \\ %{}) do
    %MuteUserRequested{
      muter_pubkey_hash: Map.get(attrs, :muter_pubkey_hash, Faker.String.base64(16)),
      muted_pubkey_hash: Map.get(attrs, :muted_pubkey_hash, Faker.String.base64(16)),
      duration_seconds: Map.get(attrs, :duration_seconds, 3600),
      timestamp: Map.get(attrs, :timestamp, DateTime.utc_now()),
      version: 1
    }
  end

  @doc """
  Builds a RoomBanRequested event.
  """
  def room_ban_requested(attrs \\ %{}) do
    %RoomBanRequested{
      admin_pubkey_hash: Map.get(attrs, :admin_pubkey_hash, Faker.String.base64(16)),
      banned_pubkey_hash: Map.get(attrs, :banned_pubkey_hash, Faker.String.base64(16)),
      room: Map.get(attrs, :room, "general"),
      reason: Map.get(attrs, :reason, "Spam"),
      duration_seconds: Map.get(attrs, :duration_seconds, 86_400),
      timestamp: Map.get(attrs, :timestamp, DateTime.utc_now()),
      version: 1
    }
  end

  @doc """
  Builds a PrivacyModeRequested event.
  """
  def privacy_mode_requested(attrs \\ %{}) do
    %PrivacyModeRequested{
      pubkey_hash: Map.get(attrs, :pubkey_hash, Faker.String.base64(16)),
      enabled: Map.get(attrs, :enabled, true),
      timestamp: Map.get(attrs, :timestamp, DateTime.utc_now()),
      version: 1
    }
  end
end
