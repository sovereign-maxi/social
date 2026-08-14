defmodule Social.LeaderboardTest do
  use ExUnit.Case, async: true

  alias Social.Events.{LeaderboardComputed, LeaderboardRequested}
  alias Social.Leaderboard
  alias Social.Test.Factories

  describe "handle/1" do
    test "computes PnL leaderboard" do
      positions = [
        %{pseudonym: "Alice", pnl_sats: 5000, updated_at: DateTime.utc_now()},
        %{pseudonym: "Bob", pnl_sats: 10_000, updated_at: DateTime.utc_now()},
        %{pseudonym: "Carol", pnl_sats: 3000, updated_at: DateTime.utc_now()}
      ]

      event = %LeaderboardRequested{
        type: :pnl,
        period: :all_time,
        limit: 10,
        positions: positions,
        timestamp: DateTime.utc_now()
      }

      {:ok, [computed]} = Leaderboard.handle(event)

      assert %LeaderboardComputed{} = computed
      assert computed.type == :pnl
      assert computed.period == :all_time
      assert length(computed.entries) == 3

      [first, second, third] = computed.entries
      assert first.rank == 1
      assert first.pseudonym == "Bob"
      assert first.value == 10_000

      assert second.rank == 2
      assert second.pseudonym == "Alice"

      assert third.rank == 3
      assert third.pseudonym == "Carol"
    end

    test "respects limit" do
      positions = Factories.build_positions(20)

      event =
        Factories.leaderboard_requested(:pnl, %{
          positions: positions,
          limit: 5
        })

      {:ok, [computed]} = Leaderboard.handle(event)

      assert length(computed.entries) == 5
    end

    test "handles empty positions" do
      event = Factories.leaderboard_requested(:pnl, %{positions: []})

      {:ok, [computed]} = Leaderboard.handle(event)

      assert computed.entries == []
    end

    test "negative limit yields no entries, not the worst performers" do
      positions = Factories.build_positions(20)

      event =
        Factories.leaderboard_requested(:pnl, %{
          positions: positions,
          limit: -5
        })

      {:ok, [computed]} = Leaderboard.handle(event)

      assert computed.entries == []
    end
  end

  describe "rank_by_pnl/1 - tie breaking" do
    test "breaks ties alphabetically by pseudonym" do
      positions = [
        %{pseudonym: "Bob", pnl_sats: 5000},
        %{pseudonym: "Alice", pnl_sats: 5000},
        %{pseudonym: "Carol", pnl_sats: 5000}
      ]

      ranked = Leaderboard.rank_by_pnl(positions)

      assert [first, second, third] = ranked
      assert first.pseudonym == "Alice"
      assert second.pseudonym == "Bob"
      assert third.pseudonym == "Carol"
    end

    test "handles negative PnL" do
      positions = [
        %{pseudonym: "Alice", pnl_sats: -1000},
        %{pseudonym: "Bob", pnl_sats: 5000},
        %{pseudonym: "Carol", pnl_sats: -5000}
      ]

      ranked = Leaderboard.rank_by_pnl(positions)

      assert [first, second, third] = ranked
      assert first.pseudonym == "Bob"
      assert first.value == 5000
      assert third.pseudonym == "Carol"
      assert third.value == -5000
    end

    test "formats positive PnL with plus sign" do
      positions = [%{pseudonym: "Alice", pnl_sats: 5000}]

      [entry] = Leaderboard.rank_by_pnl(positions)

      assert String.starts_with?(entry.formatted, "+")
    end

    test "formats negative PnL with minus sign" do
      positions = [%{pseudonym: "Alice", pnl_sats: -5000}]

      [entry] = Leaderboard.rank_by_pnl(positions)

      assert String.starts_with?(entry.formatted, "-")
    end
  end

  describe "rank_by_volume/1" do
    test "ranks by volume descending" do
      positions = [
        %{pseudonym: "Alice", volume_sats: 1_000_000},
        %{pseudonym: "Bob", volume_sats: 5_000_000},
        %{pseudonym: "Carol", volume_sats: 2_000_000}
      ]

      ranked = Leaderboard.rank_by_volume(positions)

      assert [first, second, third] = ranked
      assert first.pseudonym == "Bob"
      assert first.value == 5_000_000
      assert second.pseudonym == "Carol"
      assert third.pseudonym == "Alice"
    end

    test "breaks ties alphabetically" do
      positions = [
        %{pseudonym: "Bob", volume_sats: 1_000_000},
        %{pseudonym: "Alice", volume_sats: 1_000_000}
      ]

      ranked = Leaderboard.rank_by_volume(positions)

      assert [first, second] = ranked
      assert first.pseudonym == "Alice"
      assert second.pseudonym == "Bob"
    end
  end

  describe "rank_by_win_rate/1" do
    test "ranks by win rate descending" do
      positions = [
        %{pseudonym: "Alice", wins: 8, total_trades: 10},
        %{pseudonym: "Bob", wins: 6, total_trades: 10},
        %{pseudonym: "Carol", wins: 9, total_trades: 10}
      ]

      ranked = Leaderboard.rank_by_win_rate(positions)

      assert [first, second, third] = ranked
      assert first.pseudonym == "Carol"
      assert first.value == 90.0
      assert second.pseudonym == "Alice"
      assert third.pseudonym == "Bob"
    end

    test "excludes users with less than 10 trades" do
      positions = [
        %{pseudonym: "Alice", wins: 8, total_trades: 10},
        %{pseudonym: "Newbie", wins: 5, total_trades: 5}
      ]

      ranked = Leaderboard.rank_by_win_rate(positions)

      assert length(ranked) == 1
      assert hd(ranked).pseudonym == "Alice"
    end

    test "breaks ties alphabetically" do
      positions = [
        %{pseudonym: "Bob", wins: 8, total_trades: 10},
        %{pseudonym: "Alice", wins: 8, total_trades: 10}
      ]

      ranked = Leaderboard.rank_by_win_rate(positions)

      assert [first, second] = ranked
      assert first.pseudonym == "Alice"
      assert second.pseudonym == "Bob"
    end

    test "formats win rate as percentage" do
      positions = [%{pseudonym: "Alice", wins: 7, total_trades: 10}]

      [entry] = Leaderboard.rank_by_win_rate(positions)

      assert entry.formatted == "70.0%"
    end
  end

  describe "rank_by_streak/1" do
    test "ranks by win streak descending" do
      positions = [
        %{pseudonym: "Alice", win_streak: 3},
        %{pseudonym: "Bob", win_streak: 7},
        %{pseudonym: "Carol", win_streak: 5}
      ]

      ranked = Leaderboard.rank_by_streak(positions)

      assert [first, second, third] = ranked
      assert first.pseudonym == "Bob"
      assert first.value == 7
      assert second.pseudonym == "Carol"
      assert third.pseudonym == "Alice"
    end

    test "breaks ties alphabetically" do
      positions = [
        %{pseudonym: "Bob", win_streak: 5},
        %{pseudonym: "Alice", win_streak: 5}
      ]

      ranked = Leaderboard.rank_by_streak(positions)

      assert [first, second] = ranked
      assert first.pseudonym == "Alice"
      assert second.pseudonym == "Bob"
    end

    test "formats streak with wins suffix" do
      positions = [%{pseudonym: "Alice", win_streak: 5}]

      [entry] = Leaderboard.rank_by_streak(positions)

      assert entry.formatted == "5 wins"
    end
  end

  describe "period filtering" do
    test "all_time includes all positions" do
      now = DateTime.utc_now()
      old = DateTime.add(now, -30, :day)

      positions = [
        %{pseudonym: "Recent", pnl_sats: 1000, updated_at: now},
        %{pseudonym: "Old", pnl_sats: 2000, updated_at: old}
      ]

      event = %LeaderboardRequested{
        type: :pnl,
        period: :all_time,
        limit: 10,
        positions: positions,
        timestamp: now
      }

      {:ok, [computed]} = Leaderboard.handle(event)

      assert length(computed.entries) == 2
    end

    test "daily only includes today's updates" do
      now = DateTime.utc_now()
      yesterday = DateTime.add(now, -1, :day)

      positions = [
        %{pseudonym: "Today", pnl_sats: 1000, updated_at: now},
        %{pseudonym: "Yesterday", pnl_sats: 2000, updated_at: yesterday}
      ]

      event = %LeaderboardRequested{
        type: :pnl,
        period: :daily,
        limit: 10,
        positions: positions,
        timestamp: now
      }

      {:ok, [computed]} = Leaderboard.handle(event)

      assert length(computed.entries) == 1
      assert hd(computed.entries).pseudonym == "Today"
    end

    test "weekly includes last 7 days" do
      now = DateTime.utc_now()
      three_days_ago = DateTime.add(now, -3, :day)
      ten_days_ago = DateTime.add(now, -10, :day)

      positions = [
        %{pseudonym: "Recent", pnl_sats: 1000, updated_at: now},
        %{pseudonym: "ThreeDays", pnl_sats: 2000, updated_at: three_days_ago},
        %{pseudonym: "TenDays", pnl_sats: 3000, updated_at: ten_days_ago}
      ]

      event = %LeaderboardRequested{
        type: :pnl,
        period: :weekly,
        limit: 10,
        positions: positions,
        timestamp: now
      }

      {:ok, [computed]} = Leaderboard.handle(event)

      assert length(computed.entries) == 2
      pseudonyms = Enum.map(computed.entries, & &1.pseudonym)
      assert "Recent" in pseudonyms
      assert "ThreeDays" in pseudonyms
      refute "TenDays" in pseudonyms
    end
  end
end
