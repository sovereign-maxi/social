defmodule Social.FeedTest do
  use ExUnit.Case, async: true

  alias Social.Events.{FeedEntryCreated, FeedEntryRequested}
  alias Social.Feed
  alias Social.Test.Factories

  describe "handle/1" do
    test "creates bet_placed feed entry" do
      event =
        Factories.feed_entry_requested(:bet_placed, %{
          data: %{
            pseudonym: "SwiftWolf",
            stake_sats: 5000,
            direction: :up,
            market: "BTCUSD"
          }
        })

      {:ok, [entry]} = Feed.handle(event)

      assert %FeedEntryCreated{} = entry
      assert entry.type == :bet_placed
      assert entry.pseudonym == "SwiftWolf"
      assert String.contains?(entry.content, "SwiftWolf")
      assert String.contains?(entry.content, "5k sats")
      assert String.contains?(entry.content, "up")
      assert entry.metadata.stake_sats == 5000
    end

    test "escapes HTML in pseudonym" do
      event =
        Factories.feed_entry_requested(:bet_placed, %{
          data: %{
            pseudonym: "<script>alert(1)</script>",
            stake_sats: 5000,
            direction: :up,
            market: "BTCUSD"
          }
        })

      {:ok, [entry]} = Feed.handle(event)

      refute String.contains?(entry.content, "<script>")
      assert entry.pseudonym == "&lt;script&gt;alert(1)&lt;/script&gt;"
    end

    test "creates bet_settled feed entry for win" do
      event =
        Factories.feed_entry_requested(:bet_settled, %{
          data: %{
            pseudonym: "SwiftWolf",
            market: "BTCUSD",
            won: true,
            pnl_sats: 50_000
          }
        })

      {:ok, [entry]} = Feed.handle(event)

      assert entry.type == :bet_settled
      assert String.contains?(entry.content, "won")
      assert String.contains?(entry.content, "50k sats")
      assert entry.metadata.won == true
    end

    test "creates bet_settled feed entry for loss" do
      event =
        Factories.feed_entry_requested(:bet_settled, %{
          data: %{
            pseudonym: "SwiftWolf",
            market: "BTCUSD",
            won: false,
            pnl_sats: -50_000
          }
        })

      {:ok, [entry]} = Feed.handle(event)

      assert String.contains?(entry.content, "lost")
      assert entry.metadata.won == false
    end

    test "creates trade_filled feed entry for long" do
      event =
        Factories.feed_entry_requested(:trade_filled, %{
          data: %{
            pseudonym: "SwiftWolf",
            market: "BTCUSD",
            side: :long,
            size_sats: 1_000_000,
            price: Decimal.new("100000.00")
          }
        })

      {:ok, [entry]} = Feed.handle(event)

      assert entry.type == :trade_filled
      assert String.contains?(entry.content, "longed")
      assert String.contains?(entry.content, "1M sats")
      assert String.contains?(entry.content, "$100000")
    end

    test "creates trade_filled feed entry for short" do
      event =
        Factories.feed_entry_requested(:trade_filled, %{
          data: %{
            pseudonym: "SwiftWolf",
            market: "BTCUSD",
            side: :short,
            size_sats: 500_000,
            price: 100_000.50
          }
        })

      {:ok, [entry]} = Feed.handle(event)

      assert String.contains?(entry.content, "shorted")
    end

    test "creates rekt feed entry" do
      event =
        Factories.feed_entry_requested(:rekt, %{
          data: %{
            pseudonym: "NGMI_Trader",
            market: "BTCUSD",
            side: :long,
            loss_sats: 1_000_000
          }
        })

      {:ok, [entry]} = Feed.handle(event)

      assert entry.type == :rekt
      assert String.contains?(entry.content, "REKT")
      assert String.contains?(entry.content, "NGMI_Trader")
      assert String.contains?(entry.content, "1M sats")
    end

    test "creates position_opened feed entry" do
      event = %FeedEntryRequested{
        type: :position_opened,
        data: %{
          pseudonym: "SwiftWolf",
          market: "BTCUSD",
          side: :long,
          size_sats: 100_000,
          entry_price: Decimal.new("100000")
        },
        timestamp: DateTime.utc_now()
      }

      {:ok, [entry]} = Feed.handle(event)

      assert entry.type == :position_opened
      assert String.contains?(entry.content, "opened long")
    end

    test "creates position_closed feed entry with profit" do
      event = %FeedEntryRequested{
        type: :position_closed,
        data: %{
          pseudonym: "SwiftWolf",
          market: "BTCUSD",
          side: :long,
          pnl_sats: 50_000,
          exit_price: Decimal.new("105000")
        },
        timestamp: DateTime.utc_now()
      }

      {:ok, [entry]} = Feed.handle(event)

      assert entry.type == :position_closed
      assert String.contains?(entry.content, "profit")
    end

    test "creates position_closed feed entry with loss" do
      event = %FeedEntryRequested{
        type: :position_closed,
        data: %{
          pseudonym: "SwiftWolf",
          market: "BTCUSD",
          side: :long,
          pnl_sats: -50_000,
          exit_price: Decimal.new("95000")
        },
        timestamp: DateTime.utc_now()
      }

      {:ok, [entry]} = Feed.handle(event)

      assert String.contains?(entry.content, "loss")
    end

    test "creates generic feed entry for unknown type" do
      event = %FeedEntryRequested{
        type: :unknown_event,
        data: %{pseudonym: "SwiftWolf", custom: "data"},
        timestamp: DateTime.utc_now()
      }

      {:ok, [entry]} = Feed.handle(event)

      assert entry.type == :unknown_event
      assert entry.pseudonym == "SwiftWolf"
      assert String.contains?(entry.content, "unknown_event")
    end

    test "generates unique ids for entries" do
      event = Factories.feed_entry_requested(:bet_placed)

      {:ok, [entry1]} = Feed.handle(event)
      {:ok, [entry2]} = Feed.handle(event)

      assert entry1.id != entry2.id
    end
  end

  describe "format_sats/1" do
    test "formats BTC amounts" do
      assert Feed.format_sats(100_000_000) == "1.0 BTC"
      assert Feed.format_sats(250_000_000) == "2.5 BTC"
    end

    test "formats millions of sats" do
      assert Feed.format_sats(1_000_000) == "1M sats"
      assert Feed.format_sats(5_000_000) == "5M sats"
    end

    test "formats thousands of sats" do
      assert Feed.format_sats(1_000) == "1k sats"
      assert Feed.format_sats(50_000) == "50k sats"
    end

    test "formats small amounts" do
      assert Feed.format_sats(500) == "500 sats"
      assert Feed.format_sats(1) == "1 sats"
    end
  end

  describe "format_price/1" do
    test "formats decimal price" do
      assert Feed.format_price(Decimal.new("104523.50")) == "$104524"
    end

    test "formats float price" do
      assert Feed.format_price(104_523.5) == "$104524"
    end

    test "formats integer price" do
      assert Feed.format_price(100_000) == "$100000"
    end
  end
end
