defmodule Social do
  @moduledoc """
  Stateless social feature primitives for event-driven applications.

  This package provides pure functions for:

  - **Chat** - Message validation, editing, and deletion
  - **Feed** - Activity feed entry generation
  - **Leaderboard** - Ranking calculations with tie-breaking
  - **Alerts** - Whale alerts and REKT notifications
  - **Moderation** - User blocking, muting, and room bans
  - **Privacy** - Privacy mode for hiding activity
  - **RateLimit** - Rate limiting state helpers
  - **Notifications** - Push notification hooks

  ## Event Pattern

  All handlers follow a consistent pattern:

      @spec handle(input_event, context) :: {:ok, [output_event]} | {:error, reason, [output_event]}

  Events are pure data structures (structs) that are:
  - Serializable to JSONL
  - Versioned for schema evolution
  - Immutable once created

  ## Usage

      # Chat message handling
      alias Social.Events.{ChatMessageReceived, ChatMessageValidated}

      event = %ChatMessageReceived{
        pubkey_hash: "abc123",
        pseudonym: "SwiftWolf",
        content: "Hello world!",
        room: "general",
        timestamp: DateTime.utc_now()
      }

      case Social.Chat.handle(event, %{user_message_count: 0}) do
        {:ok, [%ChatMessageValidated{} = validated]} ->
          # Store and broadcast
          :ok

        {:error, reason, _rejected} ->
          {:error, reason}
      end

      # Leaderboard computation
      alias Social.Events.LeaderboardRequested

      event = %LeaderboardRequested{
        type: :pnl,
        period: :daily,
        limit: 10,
        positions: load_user_stats(),
        timestamp: DateTime.utc_now()
      }

      {:ok, [computed]} = Social.Leaderboard.handle(event)
      computed.entries  # [%{rank: 1, pseudonym: "...", value: ...}, ...]

  ## Stateless Design

  This package contains no state. Apps are responsible for:
  - Storing chat messages
  - Broadcasting events via channels
  - Managing rate limit counters (ETS, GenServer)
  - Tracking block/mute lists
  - Persisting leaderboard data
  """
end
