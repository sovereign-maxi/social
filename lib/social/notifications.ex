defmodule Social.Notifications do
  @moduledoc """
  Push notification event hooks.

  Defines which events should trigger push notifications.
  Apps implement the actual push delivery.

  ## Notification Types

  - `:mention` - User was mentioned in chat
  - `:rekt` - User's position was liquidated
  - `:settlement` - User's bet was settled
  - `:whale_alert` - Large activity detected (for subscribers)

  ## Usage

      # After persisting an event, check for notifications
      case Social.Notifications.should_notify?(event, context) do
        {:notify, notification} ->
          send_push(notification)

        {:notify_multiple, notifications} ->
          Enum.each(notifications, &send_push/1)

        :skip ->
          :ok
      end

  ## Context

  The context map should include:

      %{
        user_settings: %{
          "pubkey_hash" => %{
            mentions: true,
            rekt_alerts: true,
            settlement_alerts: true,
            whale_alerts: false
          }
        },
        resolve_mention: fn username -> "pubkey_hash" end,  # Optional
        recipient_pubkey_hash: "pubkey_hash"  # Required for rekt/settlement notifications
      }

  Feed entries are broadcast-bound and must never carry the author's
  `pubkey_hash` — pass the intended recipient via `:recipient_pubkey_hash`
  when checking rekt/settlement events for direct notifications.
  """

  @type notification :: %{
          pubkey_hash: String.t(),
          type: atom(),
          title: String.t(),
          body: String.t(),
          data: map()
        }

  # ─────────────────────────────────────────────────────────────
  # Should Notify?
  # ─────────────────────────────────────────────────────────────

  @doc """
  Determines if an event should trigger a notification and builds it.

  ## Parameters

  - `event` - Any social/trading event
  - `context` - %{user_settings: %{pubkey_hash => settings}}

  ## Returns

  - `{:notify, notification}` - Should send notification
  - `{:notify_multiple, [notification]}` - Multiple notifications
  - `:skip` - No notification needed

  ## Examples

      iex> event = %Social.Events.ChatMessageValidated{
      ...>   id: "msg1",
      ...>   pubkey_hash: "user1",
      ...>   pseudonym: "SwiftWolf",
      ...>   content: "Hey @CoolTrader!",
      ...>   room: "general",
      ...>   timestamp: DateTime.utc_now()
      ...> }
      iex> context = %{
      ...>   user_settings: %{"trader1" => %{mentions: true}},
      ...>   resolve_mention: fn "CoolTrader" -> "trader1" end
      ...> }
      iex> {:notify_multiple, [notification]} = Social.Notifications.should_notify?(event, context)
      iex> notification.type
      :mention
  """
  @spec should_notify?(struct(), map()) ::
          {:notify, notification()} | {:notify_multiple, [notification()]} | :skip

  # Chat mention notifications
  def should_notify?(%Social.Events.ChatMessageValidated{} = event, context) do
    resolve_fn = Map.get(context, :resolve_mention, fn _ -> nil end)
    mentions = extract_mentions(event.content)

    notifications =
      mentions
      |> Enum.map(fn username -> resolve_fn.(username) end)
      |> Enum.reject(&is_nil/1)
      |> Enum.filter(&notification_enabled?(&1, :mentions, context))
      |> Enum.map(fn pubkey_hash ->
        %{
          pubkey_hash: pubkey_hash,
          type: :mention,
          title: "#{event.pseudonym} mentioned you",
          body: truncate(event.content, 100),
          data: %{room: event.room, message_id: event.id}
        }
      end)

    case notifications do
      [] -> :skip
      _ -> {:notify_multiple, notifications}
    end
  end

  # REKT notifications
  def should_notify?(%Social.Events.FeedEntryCreated{type: :rekt} = event, context) do
    pubkey_hash = recipient_pubkey_hash(event, context)

    if pubkey_hash && notification_enabled?(pubkey_hash, :rekt_alerts, context) do
      {:notify,
       %{
         pubkey_hash: pubkey_hash,
         type: :rekt,
         title: "Position Liquidated",
         body: "Your #{event.metadata[:market]} #{event.metadata[:side]} was liquidated",
         data: event.metadata
       }}
    else
      :skip
    end
  end

  # Bet settlement notifications
  def should_notify?(%Social.Events.FeedEntryCreated{type: :bet_settled} = event, context) do
    pubkey_hash = recipient_pubkey_hash(event, context)

    if pubkey_hash && notification_enabled?(pubkey_hash, :settlement_alerts, context) do
      outcome = if event.metadata[:won], do: "won", else: "lost"

      {:notify,
       %{
         pubkey_hash: pubkey_hash,
         type: :settlement,
         title: "Bet Settled",
         body: "You #{outcome} #{format_sats(abs(event.metadata[:pnl_sats] || 0))}",
         data: event.metadata
       }}
    else
      :skip
    end
  end

  # Whale alert notifications
  def should_notify?(%Social.Events.WhaleAlert{} = event, context) do
    subscribers = get_whale_alert_subscribers(context)

    notifications =
      Enum.map(subscribers, fn pubkey_hash ->
        %{
          pubkey_hash: pubkey_hash,
          type: :whale_alert,
          title: "Whale Alert",
          body: "#{event.pseudonym} #{event.type}: #{event.formatted_amount}",
          data: %{type: event.type, amount_sats: event.amount_sats}
        }
      end)

    case notifications do
      [] -> :skip
      _ -> {:notify_multiple, notifications}
    end
  end

  # Default: no notification
  def should_notify?(_event, _context), do: :skip

  # ─────────────────────────────────────────────────────────────
  # Helpers
  # ─────────────────────────────────────────────────────────────

  # FeedEntryCreated is broadcast-bound and must never carry the
  # author's pubkey_hash — the pseudonymous model breaks if that
  # link leaks into a public feed. Direct notifications therefore
  # take the recipient from context; the metadata fallback keeps
  # pre-enriched private events working.
  defp recipient_pubkey_hash(event, context) do
    Map.get(context, :recipient_pubkey_hash) || Map.get(event.metadata, :pubkey_hash)
  end

  @doc """
  Extracts @mentions from message content.

  ## Examples

      iex> Social.Notifications.extract_mentions("Hey @alice and @bob!")
      ["alice", "bob"]

      iex> Social.Notifications.extract_mentions("No mentions here")
      []
  """
  @spec extract_mentions(String.t()) :: [String.t()]
  def extract_mentions(content) do
    Regex.scan(~r/@([a-zA-Z0-9_]+)/, content)
    |> Enum.map(fn [_, username] -> username end)
    |> Enum.uniq()
  end

  @doc """
  Checks if a notification type is enabled for a user.

  ## Parameters

  - `pubkey_hash` - User to check
  - `type` - Notification type (:mentions, :rekt_alerts, etc.)
  - `context` - %{user_settings: %{pubkey_hash => settings}}

  ## Returns

  - `true` if enabled (defaults to true if not set)
  - `false` if explicitly disabled
  """
  @spec notification_enabled?(String.t(), atom(), map()) :: boolean()
  def notification_enabled?(pubkey_hash, type, context) do
    settings = get_in(context, [:user_settings, pubkey_hash]) || %{}
    Map.get(settings, type, true)
  end

  @doc """
  Gets all users who have whale alerts enabled.

  ## Parameters

  - `context` - %{user_settings: %{pubkey_hash => settings}}

  ## Returns

  - List of pubkey_hashes with whale_alerts enabled
  """
  @spec get_whale_alert_subscribers(map()) :: [String.t()]
  def get_whale_alert_subscribers(context) do
    context
    |> Map.get(:user_settings, %{})
    |> Enum.filter(fn {_pubkey, settings} -> Map.get(settings, :whale_alerts, false) end)
    |> Enum.map(fn {pubkey, _} -> pubkey end)
  end

  # ─────────────────────────────────────────────────────────────
  # Private Functions
  # ─────────────────────────────────────────────────────────────

  defp truncate(string, max_length) do
    if String.length(string) > max_length do
      String.slice(string, 0, max_length - 3) <> "..."
    else
      string
    end
  end

  defp format_sats(sats) when sats >= 100_000_000, do: "#{Float.round(sats / 100_000_000, 2)} BTC"
  defp format_sats(sats) when sats >= 1_000_000, do: "#{div(sats, 1_000_000)}M sats"
  defp format_sats(sats) when sats >= 1_000, do: "#{div(sats, 1000)}k sats"
  defp format_sats(sats), do: "#{sats} sats"
end
