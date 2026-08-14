# Social

Stateless social feature primitives: chat message handling, activity feeds, leaderboard calculations, and whale alerts.

Source: [github.com/sovereign-maxi/social](https://github.com/sovereign-maxi/social)

## Installation

Add `social` to your dependencies in `mix.exs`:

```elixir
def deps do
  [
    {:social, path: "../social"}
  ]
end
```

## Overview

```
┌─────────────────────────────────────────────────────────────────┐
│                           social                                │
│                                                                 │
│  Events In                              Events Out              │
│  ──────────                             ──────────              │
│  ChatMessageReceived ─►┌────────────┐──► ChatMessageValidated   │
│                        │    Chat    │──► ChatMessageRejected    │
│                        └────────────┘                           │
│                                                                 │
│  FeedEntryRequested ──►┌────────────┐──► FeedEntryCreated       │
│                        │    Feed    │                           │
│                        └────────────┘                           │
│                                                                 │
│  LeaderboardRequested ►┌────────────┐──► LeaderboardComputed    │
│                        │ Leaderboard│                           │
│                        └────────────┘                           │
│                                                                 │
│  ActivityOccurred ────►┌────────────┐──► WhaleAlert             │
│                        │   Alerts   │                           │
│                        └────────────┘                           │
│                                                                 │
│  (Stateless - app manages storage and broadcast)                │
└─────────────────────────────────────────────────────────────────┘
```

## Modules

| Module | Purpose |
|--------|---------|
| `Social.Chat` | Chat message validation and processing |
| `Social.Feed` | Activity feed entry generation |
| `Social.Leaderboard` | Ranking calculations |
| `Social.Alerts` | Whale alerts and milestone detection |
| `Social.Moderation` | User blocking, muting, and room bans |
| `Social.Notifications` | Push-notification event hooks |
| `Social.Privacy` | Privacy-mode operations |
| `Social.RateLimit` | Fixed-window rate-limit helpers |
| `Social.Events` | Domain event structs |

## Usage

### Chat Messages

```elixir
alias Social.Chat
alias Social.Events.ChatMessageReceived

# Validate incoming chat message
message = %ChatMessageReceived{
  pubkey_hash: "abc123...",
  pseudonym: "CrypticWolf",
  content: "Hello everyone!",
  room: "general",
  timestamp: DateTime.utc_now()
}

config = %{
  max_length: 500,
  rate_limit_seconds: 1,
  blocked_words: ["spam", "scam"]
}

context = %{
  config: config,
  user_message_count: MyApp.RateLimiter.count(:chat, message.pubkey_hash)
}

case Chat.handle(message, context) do
  {:ok, [%ChatMessageValidated{id: id, content: content}]} ->
    # Broadcast to room subscribers
    broadcast_to_room(message.room, content)

  {:error, reason, [%ChatMessageRejected{reason: r}]} ->
    # :too_long | :rate_limited | :blocked_content | :empty
    {:error, r}
end
```

### Activity Feeds

```elixir
alias Social.Feed
alias Social.Events.FeedEntryRequested

# Generate feed entry from activity
request = %FeedEntryRequested{
  type: :bet_placed,
  data: %{
    pseudonym: "CrypticWolf",
    pair: :btc_usd,
    direction: :long,
    stake_sats: 50_000,
    entry_price: Decimal.new("104500")
  },
  timestamp: DateTime.utc_now()
}

{:ok, [%FeedEntryCreated{content: text, metadata: meta}]} = Feed.handle(request)
# content = "CrypticWolf opened a 50k sats LONG on BTC/USD at $104,500"

# Different activity types
request = %FeedEntryRequested{
  type: :position_closed,
  data: %{
    pseudonym: "WhaleHunter",
    pnl_sats: 150_000,
    pnl_percent: 25.5
  },
  timestamp: DateTime.utc_now()
}
# => "WhaleHunter closed position: +150k sats (+25.5%)"

request = %FeedEntryRequested{
  type: :rekt,
  data: %{pseudonym: "Degen42", loss_sats: 100_000},
  timestamp: DateTime.utc_now()
}
# => "Degen42 got REKT: -100k sats"
```

### Leaderboards

```elixir
alias Social.Leaderboard
alias Social.Events.LeaderboardRequested

# Calculate leaderboard
request = %LeaderboardRequested{
  type: :pnl,
  period: :weekly,
  limit: 10,
  positions: position_data,  # App provides current positions
  timestamp: DateTime.utc_now()
}

{:ok, [%LeaderboardComputed{entries: entries}]} = Leaderboard.handle(request)
# entries = [
#   %{rank: 1, pseudonym: "TopTrader", value: 500_000},
#   %{rank: 2, pseudonym: "WhaleHunter", value: 350_000},
#   ...
# ]

# Different leaderboard types
request = %LeaderboardRequested{type: :volume, period: :daily, ...}
request = %LeaderboardRequested{type: :win_rate, period: :all_time, ...}
request = %LeaderboardRequested{type: :streak, period: :weekly, ...}
```

### Whale Alerts

```elixir
alias Social.Alerts
alias Social.Events.ActivityOccurred

# Check for whale alert
activity = %ActivityOccurred{
  type: :bet_placed,
  pseudonym: "BigMoney",
  amount_sats: 1_000_000,  # 1M sats
  timestamp: DateTime.utc_now()
}

config = %{
  whale_threshold_sats: 500_000,  # 500k sats
  milestone_amounts: [100_000, 500_000, 1_000_000]
}

case Alerts.handle(activity, config) do
  {:ok, [%WhaleAlert{type: :bet, amount_sats: amt, pseudonym: name}]} ->
    # Broadcast whale alert
    broadcast_alert("WHALE ALERT: #{name} placed a #{format_sats(amt)} bet!")

  {:ok, []} ->
    # No alert (below threshold)
    :ok
end
```

## Events

### Input Events

| Event | Description |
|-------|-------------|
| `ChatMessageReceived` | Incoming chat message from user |
| `ChatMessageEditRequested` | Request to edit a message |
| `ChatMessageDeleteRequested` | Request to delete a message |
| `FeedEntryRequested` | Request to create feed entry |
| `LeaderboardRequested` | Request leaderboard calculation |
| `ActivityOccurred` | Activity that may trigger alerts |

### Output Events

| Event | Description |
|-------|-------------|
| `ChatMessageValidated` | Message passed validation |
| `ChatMessageRejected` | Message failed validation |
| `ChatMessageEdited` | Message was edited |
| `ChatMessageDeleted` | Message was deleted |
| `FeedEntryCreated` | Feed entry ready for broadcast |
| `LeaderboardComputed` | Leaderboard calculation result |
| `WhaleAlert` | Large activity detected |
| `MilestoneReached` | User reached a milestone |

## Architecture

Social is **stateless** - apps manage their own:

- Chat message storage and history
- Rate limiting per user
- Feed broadcast (PubSub, WebSocket)
- Leaderboard caching
- User blocking/muting

Example app integration:

```elixir
defmodule MyApp.ChatServer do
  use Phoenix.Channel

  def handle_in("message", %{"content" => content}, socket) do
    user = socket.assigns.user

    message = %ChatMessageReceived{
      pubkey_hash: user.pubkey_hash,
      pseudonym: user.pseudonym,
      content: content,
      room: socket.assigns.room,
      timestamp: DateTime.utc_now()
    }

    context = %{
      config: config(),
      user_message_count: get_message_count(user.pubkey_hash)
    }

    case Social.Chat.handle(message, context) do
      {:ok, [validated]} ->
        # Store message
        {:ok, stored} = MyApp.Messages.insert(validated)

        # Broadcast to room
        broadcast!(socket, "message", %{
          id: stored.id,
          pseudonym: validated.pseudonym,
          content: validated.content,
          timestamp: validated.timestamp
        })

        {:reply, :ok, socket}

      {:error, _, [%{reason: reason}]} ->
        {:reply, {:error, %{reason: reason}}, socket}
    end
  end
end
```

## Development

### Pre-commit Hook

```bash
# Enable pre-commit hooks (format, credo, tests, dialyzer)
git config core.hooksPath hooks
```

### Testing

```bash
# Run tests
mix test

# Run with coverage
mix coveralls

# Check code style
mix credo --strict
```

## Dependencies

```elixir
defp deps do
  [
    {:core, path: "../core"}
  ]
end
```

## License

MIT. See [LICENSE](LICENSE).
