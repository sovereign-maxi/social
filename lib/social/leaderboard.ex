defmodule Social.Leaderboard do
  @moduledoc """
  Leaderboard calculation.

  Pure functions to rank users by various metrics.

  ## Ranking Types

  - `:pnl` - Profit and loss (highest first)
  - `:volume` - Trading volume (highest first)
  - `:win_rate` - Win percentage (requires min 10 trades)
  - `:streak` - Current winning streak

  ## Tie-Breaking

  All rankings use pseudonym as secondary sort key to ensure
  deterministic ordering when primary values are equal.

  ## Usage

      alias Social.Events.{LeaderboardComputed, LeaderboardRequested}

      positions = [
        %{pseudonym: "Alice", pnl_sats: 5000, updated_at: DateTime.utc_now()},
        %{pseudonym: "Bob", pnl_sats: 3000, updated_at: DateTime.utc_now()}
      ]

      event = %LeaderboardRequested{
        type: :pnl,
        period: :daily,
        limit: 10,
        positions: positions,
        timestamp: DateTime.utc_now()
      }

      {:ok, [computed]} = Social.Leaderboard.handle(event)
      computed.entries  # [%{rank: 1, pseudonym: "Alice", ...}, ...]
  """

  alias Social.Events.{LeaderboardComputed, LeaderboardRequested}

  @min_trades_for_win_rate 10

  # ─────────────────────────────────────────────────────────────
  # Handle
  # ─────────────────────────────────────────────────────────────

  @doc """
  Computes leaderboard from positions/stats.

  ## Parameters

  - `event` - LeaderboardRequested with type, period, positions

  ## Returns

  - `{:ok, [LeaderboardComputed]}`

  ## Examples

      iex> positions = [
      ...>   %{pseudonym: "Alice", pnl_sats: 5000, updated_at: DateTime.utc_now()},
      ...>   %{pseudonym: "Bob", pnl_sats: 3000, updated_at: DateTime.utc_now()}
      ...> ]
      iex> event = %Social.Events.LeaderboardRequested{
      ...>   type: :pnl,
      ...>   period: :all_time,
      ...>   limit: 10,
      ...>   positions: positions,
      ...>   timestamp: DateTime.utc_now()
      ...> }
      iex> {:ok, [computed]} = Social.Leaderboard.handle(event)
      iex> hd(computed.entries).pseudonym
      "Alice"
  """
  @spec handle(LeaderboardRequested.t()) :: {:ok, [LeaderboardComputed.t()]}
  def handle(%LeaderboardRequested{} = event) do
    entries =
      event.positions
      |> filter_by_period(event.period)
      |> rank_by_type(event.type)
      # max/2: Enum.take/2 with a negative count takes from the END —
      # a bogus negative limit would rank the worst performers.
      |> Enum.take(max(event.limit, 0))
      |> Enum.with_index(1)
      |> Enum.map(fn {entry, rank} -> Map.put(entry, :rank, rank) end)

    {:ok,
     [
       %LeaderboardComputed{
         type: event.type,
         period: event.period,
         entries: entries,
         timestamp: event.timestamp,
         version: 1
       }
     ]}
  end

  # ─────────────────────────────────────────────────────────────
  # Ranking Functions
  # ─────────────────────────────────────────────────────────────

  @doc """
  Ranks positions by PnL (descending).

  Tie-breaker: pseudonym (ascending alphabetically).

  ## Examples

      iex> positions = [
      ...>   %{pseudonym: "Bob", pnl_sats: 5000},
      ...>   %{pseudonym: "Alice", pnl_sats: 5000}
      ...> ]
      iex> ranked = Social.Leaderboard.rank_by_pnl(positions)
      iex> [first, second] = ranked
      iex> {first.pseudonym, second.pseudonym}
      {"Alice", "Bob"}
  """
  @spec rank_by_pnl([map()]) :: [map()]
  def rank_by_pnl(positions) do
    positions
    |> Enum.sort_by(&{-&1.pnl_sats, &1.pseudonym})
    |> Enum.map(&%{pseudonym: &1.pseudonym, value: &1.pnl_sats, formatted: format_pnl(&1.pnl_sats)})
  end

  @doc """
  Ranks positions by volume (descending).

  Tie-breaker: pseudonym (ascending alphabetically).
  """
  @spec rank_by_volume([map()]) :: [map()]
  def rank_by_volume(positions) do
    positions
    |> Enum.sort_by(&{-&1.volume_sats, &1.pseudonym})
    |> Enum.map(
      &%{pseudonym: &1.pseudonym, value: &1.volume_sats, formatted: format_sats(&1.volume_sats)}
    )
  end

  @doc """
  Ranks positions by win rate (descending).

  Only includes users with at least #{@min_trades_for_win_rate} trades.
  Tie-breaker: pseudonym (ascending alphabetically).
  """
  @spec rank_by_win_rate([map()]) :: [map()]
  def rank_by_win_rate(positions) do
    positions
    |> Enum.filter(&(&1.total_trades >= @min_trades_for_win_rate))
    |> Enum.sort_by(fn p ->
      rate = p.wins / max(p.total_trades, 1)
      {-rate, p.pseudonym}
    end)
    |> Enum.map(fn p ->
      rate = p.wins / max(p.total_trades, 1) * 100
      %{pseudonym: p.pseudonym, value: rate, formatted: "#{Float.round(rate, 1)}%"}
    end)
  end

  @doc """
  Ranks positions by winning streak (descending).

  Tie-breaker: pseudonym (ascending alphabetically).
  """
  @spec rank_by_streak([map()]) :: [map()]
  def rank_by_streak(positions) do
    positions
    |> Enum.sort_by(&{-&1.win_streak, &1.pseudonym})
    |> Enum.map(
      &%{pseudonym: &1.pseudonym, value: &1.win_streak, formatted: "#{&1.win_streak} wins"}
    )
  end

  # ─────────────────────────────────────────────────────────────
  # Private Functions
  # ─────────────────────────────────────────────────────────────

  defp filter_by_period(positions, :all_time), do: positions

  defp filter_by_period(positions, :daily) do
    today = Date.utc_today()

    Enum.filter(positions, fn p ->
      Date.compare(DateTime.to_date(p.updated_at), today) == :eq
    end)
  end

  defp filter_by_period(positions, :weekly) do
    week_start = Date.add(Date.utc_today(), -7)

    Enum.filter(positions, fn p ->
      Date.compare(DateTime.to_date(p.updated_at), week_start) != :lt
    end)
  end

  defp rank_by_type(positions, :pnl), do: rank_by_pnl(positions)
  defp rank_by_type(positions, :volume), do: rank_by_volume(positions)
  defp rank_by_type(positions, :win_rate), do: rank_by_win_rate(positions)
  defp rank_by_type(positions, :streak), do: rank_by_streak(positions)

  defp format_pnl(sats) when sats >= 0, do: "+#{format_sats(sats)}"
  defp format_pnl(sats), do: "-#{format_sats(abs(sats))}"

  defp format_sats(sats) when sats >= 100_000_000 do
    "#{Float.round(sats / 100_000_000, 2)} BTC"
  end

  defp format_sats(sats) when sats >= 1_000_000, do: "#{div(sats, 1_000_000)}M sats"
  defp format_sats(sats) when sats >= 1_000, do: "#{div(sats, 1000)}k sats"
  defp format_sats(sats), do: "#{sats} sats"
end
