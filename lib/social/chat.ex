defmodule Social.Chat do
  @moduledoc """
  Chat message handling.

  Validates, sanitizes, and formats chat messages.
  Stateless - app manages rate limiting state.

  ## Usage

      alias Social.Events.{ChatMessageReceived, ChatMessageValidated}

      event = %ChatMessageReceived{
        pubkey_hash: "abc123",
        pseudonym: "SwiftWolf",
        content: "Hello world!",
        room: "general",
        timestamp: DateTime.utc_now()
      }

      case Social.Chat.handle(event, %{user_message_count: 0}) do
        {:ok, [%ChatMessageValidated{}]} -> :ok
        {:error, :rate_limited, _} -> :error
      end
  """

  alias Social.Events.{
    ChatMessageDeleted,
    ChatMessageDeleteRejected,
    ChatMessageDeleteRequested,
    ChatMessageEdited,
    ChatMessageEditRejected,
    ChatMessageEditRequested,
    ChatMessageReceived,
    ChatMessageRejected,
    ChatMessageValidated
  }

  @default_config %{
    max_length: 500,
    min_length: 1,
    blocked_patterns: [~r/\b(spam|scam)\b/i],
    rate_limit_messages: 10,
    # Consumed by the app-side window limiter, not by this library —
    # handle/2 only reads :rate_limit_messages from the caller's
    # context. Present so the app's limiter and the chat validator
    # share one config map.
    rate_limit_window_seconds: 60
  }

  @edit_window_seconds 300
  @delete_window_seconds 600

  # Tolerance for client clock skew on ingest. Event timestamps are
  # caller-supplied; anything beyond this is rejected, because a
  # future-dated message would otherwise hold its edit/delete window
  # open into real time. Parents should timestamp server-side.
  @timestamp_skew_seconds 60

  # ─────────────────────────────────────────────────────────────
  # Message Handling
  # ─────────────────────────────────────────────────────────────

  @doc """
  Validates and processes a chat message.

  ## Parameters

  - `event` - ChatMessageReceived event
  - `context` - %{config: ..., user_message_count: n, window_start: DateTime}

  ## Returns

  - `{:ok, [ChatMessageValidated]}`
  - `{:error, reason, [ChatMessageRejected]}`

  ## Examples

      iex> event = %Social.Events.ChatMessageReceived{
      ...>   pubkey_hash: "abc123",
      ...>   pseudonym: "SwiftWolf",
      ...>   content: "Hello!",
      ...>   room: "general",
      ...>   timestamp: DateTime.utc_now()
      ...> }
      iex> {:ok, [validated]} = Social.Chat.handle(event)
      iex> validated.content
      "Hello!"
  """
  @spec handle(ChatMessageReceived.t(), map()) ::
          {:ok, [ChatMessageValidated.t()]} | {:error, atom(), [ChatMessageRejected.t()]}
  def handle(%ChatMessageReceived{} = event, context \\ %{}) do
    config = Map.get(context, :config, @default_config)
    sanitized = sanitize(event.content)

    with :ok <- validate_timestamp(event.timestamp),
         :ok <- validate_content(event.content, config),
         # Length is measured on the ESCAPED output — that is what
         # gets stored and rendered, so the cap must apply there.
         :ok <- validate_length(sanitized, config),
         :ok <- validate_rate_limit(context, config) do
      {:ok,
       [
         %ChatMessageValidated{
           id: generate_id(),
           pubkey_hash: event.pubkey_hash,
           pseudonym: event.pseudonym,
           content: sanitized,
           room: event.room,
           timestamp: event.timestamp,
           version: 1
         }
       ]}
    else
      {:error, reason} ->
        {:error, reason,
         [
           %ChatMessageRejected{
             pubkey_hash: event.pubkey_hash,
             reason: reason,
             timestamp: event.timestamp,
             version: 1
           }
         ]}
    end
  end

  # ─────────────────────────────────────────────────────────────
  # Message Edit
  # ─────────────────────────────────────────────────────────────

  @doc """
  Edits a chat message.

  ## Parameters

  - `event` - ChatMessageEditRequested event
  - `context` - %{message: existing_message, config: ...}

  ## Returns

  - `{:ok, [ChatMessageEdited]}`
  - `{:error, reason, [ChatMessageEditRejected]}`

  ## Examples

      iex> event = %Social.Events.ChatMessageEditRequested{
      ...>   message_id: "msg123",
      ...>   pubkey_hash: "abc123",
      ...>   new_content: "Updated message",
      ...>   timestamp: DateTime.utc_now()
      ...> }
      iex> message = %{pubkey_hash: "abc123", content: "Old", timestamp: DateTime.utc_now()}
      iex> {:ok, [edited]} = Social.Chat.edit(event, %{message: message})
      iex> edited.new_content
      "Updated message"
  """
  @spec edit(ChatMessageEditRequested.t(), map()) ::
          {:ok, [ChatMessageEdited.t()]} | {:error, atom(), [ChatMessageEditRejected.t()]}
  def edit(%ChatMessageEditRequested{} = event, context) do
    message = Map.get(context, :message)
    config = Map.get(context, :config, @default_config)
    edit_window = Map.get(config, :edit_window_seconds, @edit_window_seconds)
    sanitized = sanitize(event.new_content)

    cond do
      is_nil(message) ->
        reject_edit(event, :not_found)

      message.pubkey_hash != event.pubkey_hash ->
        reject_edit(event, :not_owner)

      window_expired?(message.timestamp, edit_window) ->
        reject_edit(event, :edit_window_expired)

      String.length(sanitized) > config.max_length ->
        reject_edit(event, :too_long)

      String.length(sanitized) < config.min_length ->
        reject_edit(event, :empty)

      # The filter applies on edit exactly as on ingest — otherwise
      # a clean-then-edit shuffle bypasses moderation entirely.
      blocked_content?(event.new_content, config) ->
        reject_edit(event, :blocked_content)

      true ->
        {:ok,
         [
           %ChatMessageEdited{
             message_id: event.message_id,
             pubkey_hash: event.pubkey_hash,
             old_content: message.content,
             new_content: sanitized,
             edited_at: event.timestamp,
             timestamp: event.timestamp,
             version: 1
           }
         ]}
    end
  end

  # ─────────────────────────────────────────────────────────────
  # Message Delete
  # ─────────────────────────────────────────────────────────────

  @doc """
  Deletes a chat message.

  ## Parameters

  - `event` - ChatMessageDeleteRequested event
  - `context` - %{message: existing_message, config: ...}

  ## Returns

  - `{:ok, [ChatMessageDeleted]}`
  - `{:error, reason, [ChatMessageDeleteRejected]}`

  ## Examples

      iex> event = %Social.Events.ChatMessageDeleteRequested{
      ...>   message_id: "msg123",
      ...>   pubkey_hash: "abc123",
      ...>   timestamp: DateTime.utc_now()
      ...> }
      iex> message = %{pubkey_hash: "abc123", timestamp: DateTime.utc_now()}
      iex> {:ok, [deleted]} = Social.Chat.delete(event, %{message: message})
      iex> deleted.message_id
      "msg123"
  """
  @spec delete(ChatMessageDeleteRequested.t(), map()) ::
          {:ok, [ChatMessageDeleted.t()]} | {:error, atom(), [ChatMessageDeleteRejected.t()]}
  def delete(%ChatMessageDeleteRequested{} = event, context) do
    message = Map.get(context, :message)
    config = Map.get(context, :config, %{})
    delete_window = Map.get(config, :delete_window_seconds, @delete_window_seconds)

    cond do
      is_nil(message) ->
        reject_delete(event, :not_found)

      message.pubkey_hash != event.pubkey_hash ->
        reject_delete(event, :not_owner)

      window_expired?(message.timestamp, delete_window) ->
        reject_delete(event, :delete_window_expired)

      true ->
        {:ok,
         [
           %ChatMessageDeleted{
             message_id: event.message_id,
             pubkey_hash: event.pubkey_hash,
             deleted_at: event.timestamp,
             timestamp: event.timestamp,
             version: 1
           }
         ]}
    end
  end

  # ─────────────────────────────────────────────────────────────
  # Editability/Deletability Helpers
  # ─────────────────────────────────────────────────────────────

  @doc """
  Checks if a message is still within the edit window.

  ## Parameters

  - `message` - The message struct with `:timestamp` and `:pubkey_hash`
  - `opts` - Optional config: `:pubkey_hash` (requester), `:window_seconds`

  WARNING: omitting `:pubkey_hash` skips the ownership check entirely.
  This is a display helper only — the mutation path (`edit/2`) always
  enforces ownership.

  ## Returns

  - `{:ok, seconds_remaining}` - Message is editable, returns remaining time
  - `{:error, :not_owner}` - Requester doesn't own the message
  - `{:error, :window_expired}` - Edit window has closed

  ## Examples

      iex> message = %{pubkey_hash: "abc123", timestamp: DateTime.utc_now()}
      iex> {:ok, remaining} = Social.Chat.editable?(message, pubkey_hash: "abc123")
      iex> remaining > 0
      true
  """
  @spec editable?(map(), keyword()) :: {:ok, non_neg_integer()} | {:error, atom()}
  def editable?(message, opts \\ []) do
    requester = Keyword.get(opts, :pubkey_hash)
    window = Keyword.get(opts, :window_seconds, @edit_window_seconds)

    if requester != nil and message.pubkey_hash != requester do
      {:error, :not_owner}
    else
      check_window(message.timestamp, window)
    end
  end

  @doc """
  Checks if a message is still within the delete window.

  ## Parameters

  - `message` - The message struct with `:timestamp` and `:pubkey_hash`
  - `opts` - Optional config: `:pubkey_hash` (requester), `:window_seconds`

  WARNING: omitting `:pubkey_hash` skips the ownership check entirely.
  This is a display helper only — the mutation path (`delete/2`)
  always enforces ownership.

  ## Returns

  - `{:ok, seconds_remaining}` - Message is deletable, returns remaining time
  - `{:error, :not_owner}` - Requester doesn't own the message
  - `{:error, :window_expired}` - Delete window has closed

  ## Examples

      iex> message = %{pubkey_hash: "abc123", timestamp: DateTime.utc_now()}
      iex> {:ok, remaining} = Social.Chat.deletable?(message, pubkey_hash: "abc123")
      iex> remaining > 0
      true
  """
  @spec deletable?(map(), keyword()) :: {:ok, non_neg_integer()} | {:error, atom()}
  def deletable?(message, opts \\ []) do
    requester = Keyword.get(opts, :pubkey_hash)
    window = Keyword.get(opts, :window_seconds, @delete_window_seconds)

    if requester != nil and message.pubkey_hash != requester do
      {:error, :not_owner}
    else
      check_window(message.timestamp, window)
    end
  end

  # ─────────────────────────────────────────────────────────────
  # Config Accessors
  # ─────────────────────────────────────────────────────────────

  @doc """
  Returns the default chat configuration.
  """
  @spec default_config() :: map()
  def default_config, do: @default_config

  @doc """
  Returns the default edit window in seconds.
  """
  @spec edit_window_seconds() :: pos_integer()
  def edit_window_seconds, do: @edit_window_seconds

  @doc """
  Returns the default delete window in seconds.
  """
  @spec delete_window_seconds() :: pos_integer()
  def delete_window_seconds, do: @delete_window_seconds

  # ─────────────────────────────────────────────────────────────
  # Private Functions
  # ─────────────────────────────────────────────────────────────

  defp validate_length(content, config) do
    trimmed = String.trim(content)
    len = String.length(trimmed)

    cond do
      len < config.min_length -> {:error, :empty}
      len > config.max_length -> {:error, :too_long}
      true -> :ok
    end
  end

  defp validate_content(content, config) do
    if blocked_content?(content, config) do
      {:error, :blocked_content}
    else
      :ok
    end
  end

  defp blocked_content?(content, config) do
    Enum.any?(config.blocked_patterns, &Regex.match?(&1, content))
  end

  # Ingest gate for the timestamp-trust problem: a future-dated
  # message would hold its edit/delete window open into real time.
  # Small skew is tolerated for client clocks.
  defp validate_timestamp(timestamp) do
    if DateTime.compare(
         timestamp,
         DateTime.add(DateTime.utc_now(), @timestamp_skew_seconds, :second)
       ) ==
         :gt do
      {:error, :timestamp_in_future}
    else
      :ok
    end
  end

  defp validate_rate_limit(context, config) do
    count = Map.get(context, :user_message_count, 0)

    if count >= config.rate_limit_messages do
      {:error, :rate_limited}
    else
      :ok
    end
  end

  defp sanitize(content) do
    content
    |> String.trim()
    |> escape_html()
  end

  defp escape_html(content) do
    content
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
    |> String.replace("'", "&#39;")
  end

  defp generate_id do
    :crypto.strong_rand_bytes(16) |> Base.encode16(case: :lower)
  end

  defp reject_edit(event, reason) do
    {:error, reason,
     [
       %ChatMessageEditRejected{
         message_id: event.message_id,
         pubkey_hash: event.pubkey_hash,
         reason: reason,
         timestamp: event.timestamp,
         version: 1
       }
     ]}
  end

  defp reject_delete(event, reason) do
    {:error, reason,
     [
       %ChatMessageDeleteRejected{
         message_id: event.message_id,
         pubkey_hash: event.pubkey_hash,
         reason: reason,
         timestamp: event.timestamp,
         version: 1
       }
     ]}
  end

  defp window_expired?(message_time, window_seconds) do
    # max(0, …): a future-dated stored timestamp reads as "just
    # happened" — it gets the standard window, never an extended one.
    elapsed = max(DateTime.diff(DateTime.utc_now(), message_time, :second), 0)
    elapsed > window_seconds
  end

  defp check_window(message_time, window_seconds) do
    elapsed = max(DateTime.diff(DateTime.utc_now(), message_time, :second), 0)
    remaining = window_seconds - elapsed

    if remaining > 0 do
      {:ok, remaining}
    else
      {:error, :window_expired}
    end
  end
end
