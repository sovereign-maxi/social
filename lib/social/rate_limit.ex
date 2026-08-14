defmodule Social.RateLimit do
  @moduledoc """
  Rate limit state tracking utilities.

  This module provides helpers for apps to implement rate limiting.
  State is managed by the app (ETS, GenServer, etc).

  Windows are FIXED, not sliding: a window starts on the first action
  after the previous one expires. Up to 2× the limit can land at a
  boundary (N actions at the end of window A, N more at the start of
  window B). Acceptable for chat-grade abuse control; don't use these
  helpers where a hard per-interval ceiling is load-bearing.

  ## Usage

      # Initialize state for a user
      state = Social.RateLimit.new()

      # Record an action
      {count, new_state} = Social.RateLimit.record(state, 60)

      # Check if rate limited
      case Social.RateLimit.check(new_state, 10, 60) do
        {:ok, count} -> allow_action()
        {:error, :rate_limited} -> reject_action()
      end

  ## App Integration Example

      defmodule MyApp.ChatRateLimiter do
        use GenServer

        @table :chat_rate_limits

        def get_count(pubkey_hash) do
          case :ets.lookup(@table, pubkey_hash) do
            [{^pubkey_hash, state}] ->
              now = System.monotonic_time(:second)
              if now - state.window_start >= 60, do: 0, else: state.count
            [] ->
              0
          end
        end

        def record_message(pubkey_hash) do
          state = case :ets.lookup(@table, pubkey_hash) do
            [{^pubkey_hash, existing}] -> existing
            [] -> Social.RateLimit.new()
          end

          {_count, new_state} = Social.RateLimit.record(state, 60)
          :ets.insert(@table, {pubkey_hash, new_state})
          :ok
        end
      end
  """

  @type window_state :: %{
          count: non_neg_integer(),
          window_start: integer()
        }

  # ─────────────────────────────────────────────────────────────
  # State Management
  # ─────────────────────────────────────────────────────────────

  @doc """
  Creates initial rate limit state.

  ## Examples

      iex> state = Social.RateLimit.new()
      iex> state.count
      0
  """
  @spec new() :: window_state()
  def new do
    %{count: 0, window_start: System.monotonic_time(:second)}
  end

  @doc """
  Creates rate limit state with a specific start time.

  Useful for testing or restoring state.

  ## Examples

      iex> state = Social.RateLimit.new(1000)
      iex> state.window_start
      1000
  """
  @spec new(integer()) :: window_state()
  def new(window_start) do
    %{count: 0, window_start: window_start}
  end

  # ─────────────────────────────────────────────────────────────
  # Recording
  # ─────────────────────────────────────────────────────────────

  @doc """
  Records an action and returns updated state.

  If the window has expired, starts a fresh window.

  ## Parameters

  - `state` - Current rate limit state
  - `window_seconds` - Size of the fixed window

  ## Returns

  - `{count_in_window, updated_state}`

  ## Examples

      iex> state = Social.RateLimit.new()
      iex> {count, new_state} = Social.RateLimit.record(state, 60)
      iex> count
      1
      iex> new_state.count
      1
  """
  @spec record(window_state(), non_neg_integer()) :: {non_neg_integer(), window_state()}
  def record(state, window_seconds) do
    now = System.monotonic_time(:second)
    window_start = state.window_start

    if now - window_start >= window_seconds do
      new_state = %{count: 1, window_start: now}
      {1, new_state}
    else
      new_state = %{state | count: state.count + 1}
      {new_state.count, new_state}
    end
  end

  @doc """
  Records an action with a custom timestamp.

  Useful for testing.

  ## Parameters

  - `state` - Current rate limit state
  - `window_seconds` - Size of the fixed window
  - `now` - Current time in seconds (monotonic)

  ## Returns

  - `{count_in_window, updated_state}`
  """
  @spec record(window_state(), non_neg_integer(), integer()) :: {non_neg_integer(), window_state()}
  def record(state, window_seconds, now) do
    window_start = state.window_start

    if now - window_start >= window_seconds do
      new_state = %{count: 1, window_start: now}
      {1, new_state}
    else
      new_state = %{state | count: state.count + 1}
      {new_state.count, new_state}
    end
  end

  # ─────────────────────────────────────────────────────────────
  # Checking
  # ─────────────────────────────────────────────────────────────

  @doc """
  Checks if rate limit would be exceeded.

  ## Parameters

  - `state` - Current rate limit state
  - `max_count` - Maximum allowed in window
  - `window_seconds` - Size of the fixed window

  ## Returns

  - `{:ok, count}` - Under limit, returns current count
  - `{:error, :rate_limited}` - Would exceed limit

  ## Examples

      iex> state = %{count: 5, window_start: System.monotonic_time(:second)}
      iex> Social.RateLimit.check(state, 10, 60)
      {:ok, 5}

      iex> state = %{count: 10, window_start: System.monotonic_time(:second)}
      iex> Social.RateLimit.check(state, 10, 60)
      {:error, :rate_limited}
  """
  @spec check(window_state(), non_neg_integer(), non_neg_integer()) ::
          {:ok, non_neg_integer()} | {:error, :rate_limited}
  def check(state, max_count, window_seconds) do
    now = System.monotonic_time(:second)

    count =
      if now - state.window_start >= window_seconds do
        0
      else
        state.count
      end

    if count < max_count do
      {:ok, count}
    else
      {:error, :rate_limited}
    end
  end

  @doc """
  Checks if rate limit would be exceeded with a custom timestamp.

  Useful for testing.
  """
  @spec check(window_state(), non_neg_integer(), non_neg_integer(), integer()) ::
          {:ok, non_neg_integer()} | {:error, :rate_limited}
  def check(state, max_count, window_seconds, now) do
    count =
      if now - state.window_start >= window_seconds do
        0
      else
        state.count
      end

    if count < max_count do
      {:ok, count}
    else
      {:error, :rate_limited}
    end
  end

  # ─────────────────────────────────────────────────────────────
  # Utilities
  # ─────────────────────────────────────────────────────────────

  @doc """
  Returns remaining capacity in the current window.

  ## Parameters

  - `state` - Current rate limit state
  - `max_count` - Maximum allowed in window
  - `window_seconds` - Size of the fixed window

  ## Returns

  - Remaining actions allowed (0 if rate limited)

  ## Examples

      iex> state = %{count: 3, window_start: System.monotonic_time(:second)}
      iex> Social.RateLimit.remaining(state, 10, 60)
      7
  """
  @spec remaining(window_state(), non_neg_integer(), non_neg_integer()) :: non_neg_integer()
  def remaining(state, max_count, window_seconds) do
    now = System.monotonic_time(:second)

    count =
      if now - state.window_start >= window_seconds do
        0
      else
        state.count
      end

    max(0, max_count - count)
  end

  @doc """
  Returns seconds until the current window resets.

  ## Parameters

  - `state` - Current rate limit state
  - `window_seconds` - Size of the fixed window

  ## Returns

  - Seconds until window resets (0 if already expired)

  ## Examples

      iex> state = %{count: 10, window_start: System.monotonic_time(:second)}
      iex> seconds = Social.RateLimit.time_until_reset(state, 60)
      iex> seconds > 0
      true
  """
  @spec time_until_reset(window_state(), non_neg_integer()) :: non_neg_integer()
  def time_until_reset(state, window_seconds) do
    now = System.monotonic_time(:second)
    elapsed = now - state.window_start
    max(0, window_seconds - elapsed)
  end

  @doc """
  Resets the rate limit state.

  ## Examples

      iex> state = %{count: 10, window_start: 1000}
      iex> new_state = Social.RateLimit.reset(state)
      iex> new_state.count
      0
  """
  @spec reset(window_state()) :: window_state()
  def reset(_state) do
    new()
  end
end
