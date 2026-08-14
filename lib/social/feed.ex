defmodule Social.Feed do
  @moduledoc """
  Activity feed entry building.

  Transforms domain events into displayable feed entries.

  ## Usage

      alias Social.Events.{FeedEntryCreated, FeedEntryRequested}

      event = %FeedEntryRequested{
        type: :bet_settled,
        data: %{
          pseudonym: "SwiftWolf",
          market: "BTCUSD",
          won: true,
          pnl_sats: 50_000
        },
        timestamp: DateTime.utc_now()
      }

      {:ok, [%FeedEntryCreated{} = entry]} = Social.Feed.handle(event)
      entry.content  # "SwiftWolf won 50k sats"
  """

  alias Social.Events.{FeedEntryCreated, FeedEntryRequested}

  # ─────────────────────────────────────────────────────────────
  # Handle
  # ─────────────────────────────────────────────────────────────

  @doc """
  Creates a feed entry from an activity.

  ## Parameters

  - `event` - FeedEntryRequested with type and data

  ## Returns

  - `{:ok, [FeedEntryCreated]}`

  ## Examples

      iex> event = %Social.Events.FeedEntryRequested{
      ...>   type: :bet_placed,
      ...>   data: %{pseudonym: "SwiftWolf", stake_sats: 5000, direction: :up, market: "BTCUSD"},
      ...>   timestamp: DateTime.utc_now()
      ...> }
      iex> {:ok, [entry]} = Social.Feed.handle(event)
      iex> String.contains?(entry.content, "SwiftWolf")
      true
  """
  @spec handle(FeedEntryRequested.t()) :: {:ok, [FeedEntryCreated.t()]}
  def handle(%FeedEntryRequested{} = event) do
    entry = build_entry(event.type, escape_pseudonym(event.data), event.timestamp)
    {:ok, [entry]}
  end

  # ─────────────────────────────────────────────────────────────
  # Entry Builders (by activity type)
  # ─────────────────────────────────────────────────────────────

  defp build_entry(:bet_placed, data, timestamp) do
    %FeedEntryCreated{
      id: generate_id(),
      type: :bet_placed,
      pseudonym: data.pseudonym,
      content: "#{data.pseudonym} bet #{format_sats(data.stake_sats)} on #{data.direction}",
      metadata: %{
        market: data.market,
        direction: data.direction,
        stake_sats: data.stake_sats,
        strike_price: Map.get(data, :strike_price)
      },
      timestamp: timestamp,
      version: 1
    }
  end

  defp build_entry(:bet_settled, data, timestamp) do
    outcome = if data.won, do: "won", else: "lost"

    %FeedEntryCreated{
      id: generate_id(),
      type: :bet_settled,
      pseudonym: data.pseudonym,
      content: "#{data.pseudonym} #{outcome} #{format_sats(abs(data.pnl_sats))}",
      metadata: %{
        market: data.market,
        won: data.won,
        pnl_sats: data.pnl_sats
      },
      timestamp: timestamp,
      version: 1
    }
  end

  defp build_entry(:trade_filled, data, timestamp) do
    side = if data.side == :long, do: "longed", else: "shorted"

    %FeedEntryCreated{
      id: generate_id(),
      type: :trade_filled,
      pseudonym: data.pseudonym,
      content:
        "#{data.pseudonym} #{side} #{format_sats(data.size_sats)} at #{format_price(data.price)}",
      metadata: %{
        market: data.market,
        side: data.side,
        size_sats: data.size_sats,
        price: data.price,
        leverage: Map.get(data, :leverage)
      },
      timestamp: timestamp,
      version: 1
    }
  end

  defp build_entry(:position_opened, data, timestamp) do
    side = if data.side == :long, do: "opened long", else: "opened short"

    %FeedEntryCreated{
      id: generate_id(),
      type: :position_opened,
      pseudonym: data.pseudonym,
      content: "#{data.pseudonym} #{side} on #{data.market}",
      metadata: %{
        market: data.market,
        side: data.side,
        size_sats: data.size_sats,
        entry_price: data.entry_price,
        leverage: Map.get(data, :leverage)
      },
      timestamp: timestamp,
      version: 1
    }
  end

  defp build_entry(:position_closed, data, timestamp) do
    outcome = if data.pnl_sats >= 0, do: "profit", else: "loss"

    %FeedEntryCreated{
      id: generate_id(),
      type: :position_closed,
      pseudonym: data.pseudonym,
      content:
        "#{data.pseudonym} closed #{data.market} with #{format_sats(abs(data.pnl_sats))} #{outcome}",
      metadata: %{
        market: data.market,
        side: data.side,
        pnl_sats: data.pnl_sats,
        exit_price: data.exit_price
      },
      timestamp: timestamp,
      version: 1
    }
  end

  defp build_entry(:rekt, data, timestamp) do
    %FeedEntryCreated{
      id: generate_id(),
      type: :rekt,
      pseudonym: data.pseudonym,
      content: "#{data.pseudonym} got REKT! Lost #{format_sats(data.loss_sats)}",
      metadata: %{
        market: data.market,
        side: data.side,
        loss_sats: data.loss_sats,
        liquidation_price: Map.get(data, :liquidation_price)
      },
      timestamp: timestamp,
      version: 1
    }
  end

  defp build_entry(type, data, timestamp) do
    %FeedEntryCreated{
      id: generate_id(),
      type: type,
      pseudonym: Map.get(data, :pseudonym, "Anonymous"),
      content: "Activity: #{type}",
      metadata: data,
      timestamp: timestamp,
      version: 1
    }
  end

  # ─────────────────────────────────────────────────────────────
  # Formatting
  # ─────────────────────────────────────────────────────────────

  @doc """
  Formats satoshi amount for display.

  ## Examples

      iex> Social.Feed.format_sats(100_000_000)
      "1.0 BTC"

      iex> Social.Feed.format_sats(1_000_000)
      "1M sats"

      iex> Social.Feed.format_sats(5_000)
      "5k sats"

      iex> Social.Feed.format_sats(500)
      "500 sats"
  """
  @spec format_sats(integer()) :: String.t()
  def format_sats(sats) when sats >= 100_000_000 do
    btc = sats / 100_000_000
    "#{Float.round(btc, 4)} BTC"
  end

  def format_sats(sats) when sats >= 1_000_000 do
    "#{div(sats, 1_000_000)}M sats"
  end

  def format_sats(sats) when sats >= 1_000 do
    "#{div(sats, 1000)}k sats"
  end

  def format_sats(sats), do: "#{sats} sats"

  @doc """
  Formats price for display.

  ## Examples

      iex> Social.Feed.format_price(104523.50)
      "$104524"

      iex> Social.Feed.format_price(Decimal.new("104523.50"))
      "$104524"
  """
  @spec format_price(Decimal.t() | number()) :: String.t()
  def format_price(price) when is_struct(price, Decimal) do
    "$#{Decimal.round(price, 0)}"
  end

  def format_price(price) when is_number(price) do
    "$#{round(price)}"
  end

  # ─────────────────────────────────────────────────────────────
  # Helpers
  # ─────────────────────────────────────────────────────────────

  # The pseudonym is user-controlled text rendered into every entry.
  # Escape it once at the boundary rather than trusting each builder —
  # same escaping contract as the chat sanitizer, so a pseudonym
  # displays identically in chat and feed.
  defp escape_pseudonym(data) do
    case Map.get(data, :pseudonym) do
      pseudonym when is_binary(pseudonym) -> Map.put(data, :pseudonym, escape_html(pseudonym))
      _other -> data
    end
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
end
