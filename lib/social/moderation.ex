defmodule Social.Moderation do
  @moduledoc """
  User moderation operations.

  Handles blocking, muting, and room bans.
  Stateless - app manages block/mute lists.

  ## Usage

      alias Social.Events.{BlockUserRequested, UserBlocked}

      event = %BlockUserRequested{
        blocker_pubkey_hash: "user1",
        blocked_pubkey_hash: "spammer",
        timestamp: DateTime.utc_now()
      }

      {:ok, [%UserBlocked{}]} = Social.Moderation.block(event)
  """

  alias Social.Events.{
    BlockUserRequested,
    MuteUserRequested,
    RoomBanRequested,
    UnblockUserRequested,
    UserBannedFromRoom,
    UserBlocked,
    UserMuted,
    UserUnblocked
  }

  # ─────────────────────────────────────────────────────────────
  # Block/Unblock
  # ─────────────────────────────────────────────────────────────

  @doc """
  Blocks a user.

  ## Parameters

  - `event` - BlockUserRequested event
  - `context` - %{is_already_blocked: boolean}

  ## Returns

  - `{:ok, [UserBlocked]}` - Blocked successfully
  - `{:ok, []}` - Already blocked (idempotent)

  ## Examples

      iex> event = %Social.Events.BlockUserRequested{
      ...>   blocker_pubkey_hash: "user1",
      ...>   blocked_pubkey_hash: "spammer",
      ...>   timestamp: DateTime.utc_now()
      ...> }
      iex> {:ok, [blocked]} = Social.Moderation.block(event)
      iex> blocked.blocked_pubkey_hash
      "spammer"
  """
  @spec block(BlockUserRequested.t(), map()) :: {:ok, [UserBlocked.t()]}
  def block(%BlockUserRequested{} = event, context \\ %{}) do
    if Map.get(context, :is_already_blocked, false) do
      {:ok, []}
    else
      {:ok,
       [
         %UserBlocked{
           blocker_pubkey_hash: event.blocker_pubkey_hash,
           blocked_pubkey_hash: event.blocked_pubkey_hash,
           timestamp: event.timestamp,
           version: 1
         }
       ]}
    end
  end

  @doc """
  Unblocks a user.

  ## Parameters

  - `event` - UnblockUserRequested event
  - `context` - %{is_blocked: boolean}

  ## Returns

  - `{:ok, [UserUnblocked]}` - Unblocked successfully
  - `{:ok, []}` - Not blocked (nothing to do)

  ## Examples

      iex> event = %Social.Events.UnblockUserRequested{
      ...>   blocker_pubkey_hash: "user1",
      ...>   blocked_pubkey_hash: "friend",
      ...>   timestamp: DateTime.utc_now()
      ...> }
      iex> {:ok, [unblocked]} = Social.Moderation.unblock(event, %{is_blocked: true})
      iex> unblocked.blocked_pubkey_hash
      "friend"
  """
  @spec unblock(UnblockUserRequested.t(), map()) :: {:ok, [UserUnblocked.t()]}
  def unblock(%UnblockUserRequested{} = event, context \\ %{}) do
    if Map.get(context, :is_blocked, true) do
      {:ok,
       [
         %UserUnblocked{
           blocker_pubkey_hash: event.blocker_pubkey_hash,
           blocked_pubkey_hash: event.blocked_pubkey_hash,
           timestamp: event.timestamp,
           version: 1
         }
       ]}
    else
      {:ok, []}
    end
  end

  # ─────────────────────────────────────────────────────────────
  # Mute
  # ─────────────────────────────────────────────────────────────

  @doc """
  Mutes a user.

  ## Parameters

  - `event` - MuteUserRequested event

  ## Returns

  - `{:ok, [UserMuted]}`

  ## Examples

      iex> event = %Social.Events.MuteUserRequested{
      ...>   muter_pubkey_hash: "user1",
      ...>   muted_pubkey_hash: "annoying",
      ...>   duration_seconds: 3600,
      ...>   timestamp: DateTime.utc_now()
      ...> }
      iex> {:ok, [muted]} = Social.Moderation.mute(event)
      iex> muted.muted_pubkey_hash
      "annoying"
  """
  @spec mute(MuteUserRequested.t()) :: {:ok, [UserMuted.t()]}
  def mute(%MuteUserRequested{} = event) do
    expires_at =
      case event.duration_seconds do
        nil -> nil
        seconds -> DateTime.add(effective_from(event.timestamp), seconds, :second)
      end

    {:ok,
     [
       %UserMuted{
         muter_pubkey_hash: event.muter_pubkey_hash,
         muted_pubkey_hash: event.muted_pubkey_hash,
         expires_at: expires_at,
         timestamp: event.timestamp,
         version: 1
       }
     ]}
  end

  # ─────────────────────────────────────────────────────────────
  # Room Bans
  # ─────────────────────────────────────────────────────────────

  @doc """
  Bans a user from a room.

  ## Parameters

  - `event` - RoomBanRequested event
  - `context` - %{is_admin: boolean}

  ## Returns

  - `{:ok, [UserBannedFromRoom]}`
  - `{:error, :not_admin, []}`

  ## Examples

      iex> event = %Social.Events.RoomBanRequested{
      ...>   admin_pubkey_hash: "admin1",
      ...>   banned_pubkey_hash: "troll",
      ...>   room: "general",
      ...>   reason: "Spam",
      ...>   duration_seconds: 86400,
      ...>   timestamp: DateTime.utc_now()
      ...> }
      iex> {:ok, [banned]} = Social.Moderation.ban_from_room(event, %{is_admin: true})
      iex> banned.banned_pubkey_hash
      "troll"
  """
  @spec ban_from_room(RoomBanRequested.t(), map()) ::
          {:ok, [UserBannedFromRoom.t()]} | {:error, :not_admin, []}
  def ban_from_room(%RoomBanRequested{} = event, context) do
    if Map.get(context, :is_admin, false) do
      expires_at =
        case event.duration_seconds do
          nil -> nil
          seconds -> DateTime.add(effective_from(event.timestamp), seconds, :second)
        end

      {:ok,
       [
         %UserBannedFromRoom{
           banned_pubkey_hash: event.banned_pubkey_hash,
           room: event.room,
           reason: event.reason,
           expires_at: expires_at,
           timestamp: event.timestamp,
           version: 1
         }
       ]}
    else
      {:error, :not_admin, []}
    end
  end

  # ─────────────────────────────────────────────────────────────
  # Visibility Checking
  # ─────────────────────────────────────────────────────────────

  @doc """
  Checks if a user should see another user's messages.

  ## Parameters

  - `viewer_pubkey_hash` - Who is viewing
  - `author_pubkey_hash` - Who wrote the message
  - `context` - %{blocked: MapSet, muted: %{pubkey => expires_at}}

  ## Returns

  - `:visible` - Show the message
  - `:blocked` - User is blocked
  - `:muted` - User is muted

  ## Examples

      iex> context = %{blocked: MapSet.new(["spammer"]), muted: %{}}
      iex> Social.Moderation.visibility("user1", "spammer", context)
      :blocked

      iex> Social.Moderation.visibility("user1", "friend", context)
      :visible
  """
  @spec visibility(String.t(), String.t(), map()) :: :visible | :blocked | :muted
  def visibility(_viewer_pubkey_hash, author_pubkey_hash, context) do
    blocked = Map.get(context, :blocked, MapSet.new())
    muted = Map.get(context, :muted, %{})

    cond do
      MapSet.member?(blocked, author_pubkey_hash) ->
        :blocked

      muted_and_active?(muted, author_pubkey_hash) ->
        :muted

      true ->
        :visible
    end
  end

  @doc """
  Checks if a user is currently muted (not expired).

  ## Parameters

  - `muted` - Map of pubkey_hash => expires_at (DateTime or nil for permanent)
  - `pubkey_hash` - User to check

  ## Returns

  - `true` - User is muted and mute has not expired
  - `false` - User is not muted or mute has expired
  """
  @spec muted_and_active?(map(), String.t()) :: boolean()
  def muted_and_active?(muted, pubkey_hash) do
    case Map.fetch(muted, pubkey_hash) do
      :error -> false
      {:ok, nil} -> true
      {:ok, expires_at} -> DateTime.compare(DateTime.utc_now(), expires_at) == :lt
    end
  end

  @doc """
  Filters a list of messages to only include visible ones for a viewer.

  ## Examples

      iex> messages = [
      ...>   %{author_pubkey_hash: "friend", content: "hi"},
      ...>   %{author_pubkey_hash: "spammer", content: "buy this"}
      ...> ]
      iex> context = %{blocked: MapSet.new(["spammer"]), muted: %{}}
      iex> visible = Social.Moderation.filter_visible(messages, "user1", context)
      iex> length(visible)
      1
  """
  @spec filter_visible([map()], String.t(), map()) :: [map()]
  def filter_visible(messages, viewer_pubkey_hash, context) do
    Enum.filter(messages, fn msg ->
      author = Map.get(msg, :author_pubkey_hash) || Map.get(msg, :pubkey_hash)
      visibility(viewer_pubkey_hash, author, context) == :visible
    end)
  end

  # Event timestamps are caller-supplied. Clamping future dates to
  # "now" keeps a bogus future timestamp from stretching a mute/ban
  # duration into real time.
  defp effective_from(timestamp) do
    now = DateTime.utc_now()
    if DateTime.compare(timestamp, now) == :gt, do: now, else: timestamp
  end
end
