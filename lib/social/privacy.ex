defmodule Social.Privacy do
  @moduledoc """
  Privacy mode operations.

  When privacy mode is enabled:
  - User's trades/bets don't appear in public feed
  - User doesn't appear on leaderboards
  - User can still see their own activity
  - Chat messages still visible (use mute/block for that)

  ## Usage

      alias Social.Events.{PrivacyModeChanged, PrivacyModeRequested}

      event = %PrivacyModeRequested{
        pubkey_hash: "user1",
        enabled: true,
        timestamp: DateTime.utc_now()
      }

      {:ok, [%PrivacyModeChanged{enabled: true}]} = Social.Privacy.set_privacy_mode(event)
  """

  alias Social.Events.{PrivacyModeChanged, PrivacyModeRequested}

  # ─────────────────────────────────────────────────────────────
  # Privacy Mode
  # ─────────────────────────────────────────────────────────────

  @doc """
  Changes a user's privacy mode setting.

  ## Parameters

  - `event` - PrivacyModeRequested event

  ## Returns

  - `{:ok, [PrivacyModeChanged]}`

  ## Examples

      iex> event = %Social.Events.PrivacyModeRequested{
      ...>   pubkey_hash: "user1",
      ...>   enabled: true,
      ...>   timestamp: DateTime.utc_now()
      ...> }
      iex> {:ok, [changed]} = Social.Privacy.set_privacy_mode(event)
      iex> changed.enabled
      true
  """
  @spec set_privacy_mode(PrivacyModeRequested.t()) :: {:ok, [PrivacyModeChanged.t()]}
  def set_privacy_mode(%PrivacyModeRequested{} = event) do
    {:ok,
     [
       %PrivacyModeChanged{
         pubkey_hash: event.pubkey_hash,
         enabled: event.enabled,
         timestamp: event.timestamp,
         version: 1
       }
     ]}
  end

  # ─────────────────────────────────────────────────────────────
  # Visibility Checking
  # ─────────────────────────────────────────────────────────────

  @doc """
  Checks if user's activity should be visible in public feeds.

  ## Parameters

  - `pubkey_hash` - User to check
  - `context` - %{privacy_settings: %{pubkey_hash => boolean}}

  ## Returns

  - `true` - Activity should be shown (privacy mode off or not set)
  - `false` - Activity should be hidden (privacy mode on)

  ## Examples

      iex> context = %{privacy_settings: %{"user1" => true}}
      iex> Social.Privacy.public?("user1", context)
      false

      iex> Social.Privacy.public?("user2", context)
      true
  """
  @spec public?(String.t(), map()) :: boolean()
  def public?(pubkey_hash, context) do
    privacy_settings = Map.get(context, :privacy_settings, %{})
    not Map.get(privacy_settings, pubkey_hash, false)
  end

  @doc """
  Filters a list of entries to only include public users.

  Useful for leaderboards and feed generation.

  ## Parameters

  - `entries` - List of maps with :pubkey_hash or :pubkey field
  - `context` - %{privacy_settings: %{pubkey_hash => boolean}}

  ## Returns

  - List of entries from users without privacy mode enabled.
    Entries carrying no `:pubkey_hash`/`:pubkey` identity are
    EXCLUDED — the filter fails closed on uncheckable rows.

  ## Examples

      iex> entries = [
      ...>   %{pubkey_hash: "user1", pnl_sats: 5000},
      ...>   %{pubkey_hash: "user2", pnl_sats: 3000}
      ...> ]
      iex> context = %{privacy_settings: %{"user1" => true}}
      iex> filtered = Social.Privacy.filter_public(entries, context)
      iex> length(filtered)
      1
  """
  @spec filter_public([map()], map()) :: [map()]
  def filter_public(entries, context) do
    Enum.filter(entries, fn entry ->
      case Map.get(entry, :pubkey_hash) || Map.get(entry, :pubkey) do
        # Fail closed: an entry with no identity can't be
        # privacy-checked, so it doesn't belong in a public listing.
        nil -> false
        pubkey_hash -> public?(pubkey_hash, context)
      end
    end)
  end

  @doc """
  Checks if a user should see their own private activity.

  Even with privacy mode on, users can see their own activity.

  ## Parameters

  - `viewer_pubkey_hash` - Who is viewing
  - `activity_pubkey_hash` - Who the activity belongs to
  - `context` - %{privacy_settings: %{pubkey_hash => boolean}}

  ## Returns

  - `true` - Viewer can see the activity
  - `false` - Activity should be hidden
  """
  @spec can_view_activity?(String.t(), String.t(), map()) :: boolean()
  def can_view_activity?(viewer_pubkey_hash, activity_pubkey_hash, context) do
    # Users can always see their own activity
    viewer_pubkey_hash == activity_pubkey_hash or public?(activity_pubkey_hash, context)
  end
end
