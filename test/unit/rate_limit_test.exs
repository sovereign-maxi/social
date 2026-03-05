defmodule Social.RateLimitTest do
  use ExUnit.Case, async: true

  alias Social.RateLimit

  describe "new/0" do
    test "creates initial state with zero count" do
      state = RateLimit.new()

      assert state.count == 0
      assert is_integer(state.window_start)
    end
  end

  describe "new/1" do
    test "creates state with custom window start" do
      state = RateLimit.new(1000)

      assert state.count == 0
      assert state.window_start == 1000
    end
  end

  describe "record/2" do
    test "increments count in same window" do
      state = RateLimit.new()

      {count1, state1} = RateLimit.record(state, 60)
      assert count1 == 1
      assert state1.count == 1

      {count2, state2} = RateLimit.record(state1, 60)
      assert count2 == 2
      assert state2.count == 2
    end

    test "resets count when window expires" do
      # Start window 100 seconds ago
      old_start = System.monotonic_time(:second) - 100
      state = %{count: 5, window_start: old_start}

      # With 60 second window, should reset
      {count, new_state} = RateLimit.record(state, 60)

      assert count == 1
      assert new_state.count == 1
      assert new_state.window_start > old_start
    end
  end

  describe "record/3 with custom timestamp" do
    test "increments count in same window" do
      state = RateLimit.new(1000)

      {count, new_state} = RateLimit.record(state, 60, 1030)

      assert count == 1
      assert new_state.count == 1
      assert new_state.window_start == 1000
    end

    test "resets when window expires" do
      state = %{count: 5, window_start: 1000}

      {count, new_state} = RateLimit.record(state, 60, 1100)

      assert count == 1
      assert new_state.count == 1
      assert new_state.window_start == 1100
    end
  end

  describe "check/3" do
    test "returns ok when under limit" do
      state = %{count: 5, window_start: System.monotonic_time(:second)}

      assert {:ok, 5} = RateLimit.check(state, 10, 60)
    end

    test "returns error when at limit" do
      state = %{count: 10, window_start: System.monotonic_time(:second)}

      assert {:error, :rate_limited} = RateLimit.check(state, 10, 60)
    end

    test "returns error when over limit" do
      state = %{count: 15, window_start: System.monotonic_time(:second)}

      assert {:error, :rate_limited} = RateLimit.check(state, 10, 60)
    end

    test "returns ok with zero count when window expired" do
      old_start = System.monotonic_time(:second) - 100
      state = %{count: 15, window_start: old_start}

      assert {:ok, 0} = RateLimit.check(state, 10, 60)
    end
  end

  describe "check/4 with custom timestamp" do
    test "returns ok when under limit" do
      state = %{count: 5, window_start: 1000}

      assert {:ok, 5} = RateLimit.check(state, 10, 60, 1030)
    end

    test "returns error when at limit" do
      state = %{count: 10, window_start: 1000}

      assert {:error, :rate_limited} = RateLimit.check(state, 10, 60, 1030)
    end

    test "returns ok when window expired" do
      state = %{count: 15, window_start: 1000}

      assert {:ok, 0} = RateLimit.check(state, 10, 60, 1100)
    end
  end

  describe "remaining/3" do
    test "returns remaining capacity" do
      state = %{count: 3, window_start: System.monotonic_time(:second)}

      assert RateLimit.remaining(state, 10, 60) == 7
    end

    test "returns zero when at limit" do
      state = %{count: 10, window_start: System.monotonic_time(:second)}

      assert RateLimit.remaining(state, 10, 60) == 0
    end

    test "returns zero when over limit" do
      state = %{count: 15, window_start: System.monotonic_time(:second)}

      assert RateLimit.remaining(state, 10, 60) == 0
    end

    test "returns max when window expired" do
      old_start = System.monotonic_time(:second) - 100
      state = %{count: 10, window_start: old_start}

      assert RateLimit.remaining(state, 10, 60) == 10
    end
  end

  describe "time_until_reset/2" do
    test "returns time remaining in window" do
      now = System.monotonic_time(:second)
      state = %{count: 5, window_start: now}

      remaining = RateLimit.time_until_reset(state, 60)

      assert remaining > 0
      assert remaining <= 60
    end

    test "returns zero when window expired" do
      old_start = System.monotonic_time(:second) - 100
      state = %{count: 5, window_start: old_start}

      assert RateLimit.time_until_reset(state, 60) == 0
    end
  end

  describe "reset/1" do
    test "resets state to zero count" do
      state = %{count: 10, window_start: 1000}

      new_state = RateLimit.reset(state)

      assert new_state.count == 0
      assert new_state.window_start != 1000
    end
  end

  describe "integration: rate limiting flow" do
    test "allows actions until limit reached" do
      state = RateLimit.new()

      # Record 10 actions
      {final_state, results} =
        Enum.reduce(1..10, {state, []}, fn _, {s, acc} ->
          {count, new_state} = RateLimit.record(s, 60)
          check_result = RateLimit.check(new_state, 10, 60)
          {new_state, [{count, check_result} | acc]}
        end)

      # Results are in reverse order (prepended), so reverse them
      results = Enum.reverse(results)

      # First 9 should succeed (count 1-9, all under limit)
      first_nine = Enum.take(results, 9)

      assert Enum.all?(first_nine, fn {_, result} ->
               match?({:ok, _}, result)
             end)

      # 10th should hit limit (count is 10, which equals max_count)
      {10, {:error, :rate_limited}} = Enum.at(results, 9)

      # Final state should have count 10
      assert final_state.count == 10
    end
  end
end
