defmodule Social.Events do
  @moduledoc """
  Event structs for social features.

  All events are versioned and serializable.
  """

  # ─────────────────────────────────────────────────────────────
  # Chat Events
  # ─────────────────────────────────────────────────────────────

  defmodule ChatMessageReceived do
    @moduledoc "Incoming chat message from user"
    @type t :: %__MODULE__{
            pubkey_hash: String.t(),
            pseudonym: String.t(),
            content: String.t(),
            room: String.t(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:pubkey_hash, :pseudonym, :content, :room, :timestamp, version: 1]
  end

  defmodule ChatMessageValidated do
    @moduledoc "Chat message passed validation"
    @type t :: %__MODULE__{
            id: String.t(),
            pubkey_hash: String.t(),
            pseudonym: String.t(),
            content: String.t(),
            room: String.t(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:id, :pubkey_hash, :pseudonym, :content, :room, :timestamp, version: 1]
  end

  defmodule ChatMessageRejected do
    @moduledoc "Chat message failed validation"
    @type t :: %__MODULE__{
            pubkey_hash: String.t(),
            reason: atom(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    # reason: :too_long | :rate_limited | :blocked_content | :empty | :timestamp_in_future
    defstruct [:pubkey_hash, :reason, :timestamp, version: 1]
  end

  defmodule ChatMessageEditRequested do
    @moduledoc "Request to edit a chat message"
    @type t :: %__MODULE__{
            message_id: String.t(),
            pubkey_hash: String.t(),
            new_content: String.t(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:message_id, :pubkey_hash, :new_content, :timestamp, version: 1]
  end

  defmodule ChatMessageEdited do
    @moduledoc "Chat message was edited"
    @type t :: %__MODULE__{
            message_id: String.t(),
            pubkey_hash: String.t(),
            old_content: String.t(),
            new_content: String.t(),
            edited_at: DateTime.t(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [
      :message_id,
      :pubkey_hash,
      :old_content,
      :new_content,
      :edited_at,
      :timestamp,
      version: 1
    ]
  end

  defmodule ChatMessageEditRejected do
    @moduledoc "Chat message edit failed"
    @type t :: %__MODULE__{
            message_id: String.t(),
            pubkey_hash: String.t(),
            reason: atom(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    # reason: :not_found | :not_owner | :edit_window_expired | :too_long | :empty | :blocked_content
    defstruct [:message_id, :pubkey_hash, :reason, :timestamp, version: 1]
  end

  defmodule ChatMessageDeleteRequested do
    @moduledoc "Request to delete a chat message"
    @type t :: %__MODULE__{
            message_id: String.t(),
            pubkey_hash: String.t(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:message_id, :pubkey_hash, :timestamp, version: 1]
  end

  defmodule ChatMessageDeleted do
    @moduledoc "Chat message was deleted"
    @type t :: %__MODULE__{
            message_id: String.t(),
            pubkey_hash: String.t(),
            deleted_at: DateTime.t(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:message_id, :pubkey_hash, :deleted_at, :timestamp, version: 1]
  end

  defmodule ChatMessageDeleteRejected do
    @moduledoc "Chat message delete failed"
    @type t :: %__MODULE__{
            message_id: String.t(),
            pubkey_hash: String.t(),
            reason: atom(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    # reason: :not_found | :not_owner | :delete_window_expired
    defstruct [:message_id, :pubkey_hash, :reason, :timestamp, version: 1]
  end

  # ─────────────────────────────────────────────────────────────
  # Feed Events
  # ─────────────────────────────────────────────────────────────

  defmodule FeedEntryRequested do
    @moduledoc "Request to create feed entry from activity"
    @type t :: %__MODULE__{
            type: atom(),
            data: map(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    # type: :bet_placed | :bet_settled | :trade_filled | :position_opened | :position_closed | :rekt
    defstruct [:type, :data, :timestamp, version: 1]
  end

  defmodule FeedEntryCreated do
    @moduledoc "Feed entry ready for broadcast"
    @type t :: %__MODULE__{
            id: String.t(),
            type: atom(),
            pseudonym: String.t(),
            content: String.t(),
            metadata: map(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:id, :type, :pseudonym, :content, :metadata, :timestamp, version: 1]
  end

  # ─────────────────────────────────────────────────────────────
  # Leaderboard Events
  # ─────────────────────────────────────────────────────────────

  defmodule LeaderboardRequested do
    @moduledoc "Request leaderboard calculation"
    @type t :: %__MODULE__{
            type: atom(),
            period: atom(),
            limit: pos_integer(),
            positions: list(map()),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    # type: :pnl | :volume | :win_rate | :streak
    # period: :daily | :weekly | :all_time
    defstruct [:type, :period, :limit, :positions, :timestamp, version: 1]
  end

  defmodule LeaderboardComputed do
    @moduledoc "Leaderboard calculation result"
    @type t :: %__MODULE__{
            type: atom(),
            period: atom(),
            entries: list(map()),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    # entries: [%{rank: 1, pseudonym: "...", value: ...}, ...]
    defstruct [:type, :period, :entries, :timestamp, version: 1]
  end

  # ─────────────────────────────────────────────────────────────
  # Alert Events
  # ─────────────────────────────────────────────────────────────

  defmodule ActivityOccurred do
    @moduledoc "Activity that might trigger an alert"
    @type t :: %__MODULE__{
            type: atom(),
            pubkey_hash: String.t(),
            pseudonym: String.t(),
            amount_sats: non_neg_integer(),
            metadata: map(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    # type: :bet | :trade | :deposit | :withdrawal
    defstruct [:type, :pubkey_hash, :pseudonym, :amount_sats, :metadata, :timestamp, version: 1]
  end

  defmodule WhaleAlert do
    @moduledoc "Large activity detected"
    @type t :: %__MODULE__{
            type: atom(),
            pseudonym: String.t(),
            amount_sats: non_neg_integer(),
            formatted_amount: String.t(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:type, :pseudonym, :amount_sats, :formatted_amount, :timestamp, version: 1]
  end

  defmodule RektAlert do
    @moduledoc "User got liquidated/rekt"
    @type t :: %__MODULE__{
            pseudonym: String.t(),
            loss_sats: non_neg_integer(),
            market: String.t(),
            side: atom(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:pseudonym, :loss_sats, :market, :side, :timestamp, version: 1]
  end

  # ─────────────────────────────────────────────────────────────
  # Moderation Events
  # ─────────────────────────────────────────────────────────────

  defmodule BlockUserRequested do
    @moduledoc "Request to block a user"
    @type t :: %__MODULE__{
            blocker_pubkey_hash: String.t(),
            blocked_pubkey_hash: String.t(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:blocker_pubkey_hash, :blocked_pubkey_hash, :timestamp, version: 1]
  end

  defmodule UserBlocked do
    @moduledoc "User blocked successfully"
    @type t :: %__MODULE__{
            blocker_pubkey_hash: String.t(),
            blocked_pubkey_hash: String.t(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:blocker_pubkey_hash, :blocked_pubkey_hash, :timestamp, version: 1]
  end

  defmodule UnblockUserRequested do
    @moduledoc "Request to unblock a user"
    @type t :: %__MODULE__{
            blocker_pubkey_hash: String.t(),
            blocked_pubkey_hash: String.t(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:blocker_pubkey_hash, :blocked_pubkey_hash, :timestamp, version: 1]
  end

  defmodule UserUnblocked do
    @moduledoc "User unblocked successfully"
    @type t :: %__MODULE__{
            blocker_pubkey_hash: String.t(),
            blocked_pubkey_hash: String.t(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:blocker_pubkey_hash, :blocked_pubkey_hash, :timestamp, version: 1]
  end

  defmodule MuteUserRequested do
    @moduledoc "Request to mute a user (hide their messages, they don't know)"
    @type t :: %__MODULE__{
            muter_pubkey_hash: String.t(),
            muted_pubkey_hash: String.t(),
            duration_seconds: non_neg_integer() | nil,
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    # duration_seconds: nil for permanent, or seconds until auto-unmute
    defstruct [:muter_pubkey_hash, :muted_pubkey_hash, :duration_seconds, :timestamp, version: 1]
  end

  defmodule UserMuted do
    @moduledoc "User muted successfully"
    @type t :: %__MODULE__{
            muter_pubkey_hash: String.t(),
            muted_pubkey_hash: String.t(),
            expires_at: DateTime.t() | nil,
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:muter_pubkey_hash, :muted_pubkey_hash, :expires_at, :timestamp, version: 1]
  end

  defmodule UserUnmuted do
    @moduledoc "User unmuted"
    @type t :: %__MODULE__{
            muter_pubkey_hash: String.t(),
            muted_pubkey_hash: String.t(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:muter_pubkey_hash, :muted_pubkey_hash, :timestamp, version: 1]
  end

  defmodule RoomBanRequested do
    @moduledoc "Request to ban user from room (admin action)"
    @type t :: %__MODULE__{
            admin_pubkey_hash: String.t(),
            banned_pubkey_hash: String.t(),
            room: String.t(),
            reason: String.t() | nil,
            duration_seconds: non_neg_integer() | nil,
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [
      :admin_pubkey_hash,
      :banned_pubkey_hash,
      :room,
      :reason,
      :duration_seconds,
      :timestamp,
      version: 1
    ]
  end

  defmodule UserBannedFromRoom do
    @moduledoc "User banned from room"
    @type t :: %__MODULE__{
            banned_pubkey_hash: String.t(),
            room: String.t(),
            reason: String.t() | nil,
            expires_at: DateTime.t() | nil,
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:banned_pubkey_hash, :room, :reason, :expires_at, :timestamp, version: 1]
  end

  defmodule UserUnbannedFromRoom do
    @moduledoc "User unbanned from room"
    @type t :: %__MODULE__{
            banned_pubkey_hash: String.t(),
            room: String.t(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:banned_pubkey_hash, :room, :timestamp, version: 1]
  end

  # ─────────────────────────────────────────────────────────────
  # Privacy Mode Events
  # ─────────────────────────────────────────────────────────────

  defmodule PrivacyModeRequested do
    @moduledoc "Request to enable/disable privacy mode"
    @type t :: %__MODULE__{
            pubkey_hash: String.t(),
            enabled: boolean(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:pubkey_hash, :enabled, :timestamp, version: 1]
  end

  defmodule PrivacyModeChanged do
    @moduledoc "Privacy mode changed"
    @type t :: %__MODULE__{
            pubkey_hash: String.t(),
            enabled: boolean(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:pubkey_hash, :enabled, :timestamp, version: 1]
  end

  # ─────────────────────────────────────────────────────────────
  # Notification Settings Events
  # ─────────────────────────────────────────────────────────────

  defmodule NotificationSettingsUpdated do
    @moduledoc "User updated notification preferences"
    @type t :: %__MODULE__{
            pubkey_hash: String.t(),
            settings: map(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    # settings: %{mentions: bool, rekt_alerts: bool, settlement_alerts: bool, whale_alerts: bool}
    defstruct [:pubkey_hash, :settings, :timestamp, version: 1]
  end

  # ─────────────────────────────────────────────────────────────
  # Room Management Events
  # ─────────────────────────────────────────────────────────────

  defmodule RoomCreated do
    @moduledoc "Chat room created"
    @type t :: %__MODULE__{
            room_id: String.t(),
            name: String.t(),
            created_by: String.t(),
            is_public: boolean(),
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:room_id, :name, :created_by, :is_public, :timestamp, version: 1]
  end

  defmodule RoomDeleted do
    @moduledoc "Chat room deleted"
    @type t :: %__MODULE__{
            room_id: String.t(),
            deleted_by: String.t(),
            reason: String.t() | nil,
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:room_id, :deleted_by, :reason, :timestamp, version: 1]
  end

  # ─────────────────────────────────────────────────────────────
  # Admin Moderation Events
  # ─────────────────────────────────────────────────────────────

  defmodule ChatMessageRemovedByAdmin do
    @moduledoc "Message removed by admin/moderator"
    @type t :: %__MODULE__{
            message_id: String.t(),
            room: String.t(),
            removed_by: String.t(),
            reason: String.t() | nil,
            timestamp: DateTime.t(),
            version: pos_integer()
          }
    defstruct [:message_id, :room, :removed_by, :reason, :timestamp, version: 1]
  end
end
