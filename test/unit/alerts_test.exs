defmodule Social.AlertsTest do
  use ExUnit.Case, async: true

  alias Social.Alerts
  alias Social.Events.{ActivityOccurred, RektAlert, WhaleAlert}
  alias Social.Test.Factories

  describe "handle/2" do
    test "creates whale alert for bet above threshold" do
      event =
        Factories.activity_occurred(:bet, %{
          pseudonym: "Whale",
          amount_sats: 15_000_000
        })

      {:ok, [alert]} = Alerts.handle(event)

      assert %WhaleAlert{} = alert
      assert alert.type == :bet
      assert alert.pseudonym == "Whale"
      assert alert.amount_sats == 15_000_000
      assert alert.formatted_amount == "15M sats"
    end

    test "returns empty list for bet below threshold" do
      event = Factories.activity_occurred(:bet, %{amount_sats: 5_000_000})

      assert {:ok, []} = Alerts.handle(event)
    end

    test "creates whale alert for trade above threshold" do
      event =
        Factories.activity_occurred(:trade, %{
          pseudonym: "BigTrader",
          amount_sats: 100_000_000
        })

      {:ok, [alert]} = Alerts.handle(event)

      assert alert.type == :trade
      assert alert.formatted_amount == "1.0 BTC"
    end

    test "returns empty list for trade below threshold" do
      event = Factories.activity_occurred(:trade, %{amount_sats: 10_000_000})

      assert {:ok, []} = Alerts.handle(event)
    end

    test "creates whale alert for deposit above threshold" do
      event =
        Factories.activity_occurred(:deposit, %{
          pseudonym: "Depositor",
          amount_sats: 200_000_000
        })

      {:ok, [alert]} = Alerts.handle(event)

      assert alert.type == :deposit
      assert alert.formatted_amount == "2.0 BTC"
    end

    test "creates whale alert for withdrawal above threshold" do
      event =
        Factories.activity_occurred(:withdrawal, %{
          pseudonym: "Withdrawer",
          amount_sats: 150_000_000
        })

      {:ok, [alert]} = Alerts.handle(event)

      assert alert.type == :withdrawal
    end

    test "returns empty for unknown activity type" do
      event = %ActivityOccurred{
        type: :unknown,
        pubkey_hash: "abc123",
        pseudonym: "User",
        amount_sats: 1_000_000_000,
        metadata: %{},
        timestamp: DateTime.utc_now()
      }

      assert {:ok, []} = Alerts.handle(event)
    end

    test "uses custom thresholds" do
      event = Factories.activity_occurred(:bet, %{amount_sats: 5_000_000})

      # Below default threshold
      assert {:ok, []} = Alerts.handle(event)

      # With lower custom threshold
      config = %{whale_bet_sats: 1_000_000}
      {:ok, [alert]} = Alerts.handle(event, config)

      assert %WhaleAlert{} = alert
    end
  end

  describe "rekt/1" do
    test "creates rekt alert" do
      data = %{
        pseudonym: "NGMI_Trader",
        loss_sats: 500_000,
        market: "BTCUSD",
        side: :long,
        timestamp: DateTime.utc_now()
      }

      {:ok, [alert]} = Alerts.rekt(data)

      assert %RektAlert{} = alert
      assert alert.pseudonym == "NGMI_Trader"
      assert alert.loss_sats == 500_000
      assert alert.market == "BTCUSD"
      assert alert.side == :long
    end
  end

  describe "whale?/3" do
    test "returns true for bet above threshold" do
      assert Alerts.whale?(:bet, 15_000_000) == true
    end

    test "returns false for bet below threshold" do
      assert Alerts.whale?(:bet, 5_000_000) == false
    end

    test "returns true for trade above threshold" do
      assert Alerts.whale?(:trade, 50_000_000) == true
    end

    test "returns false for trade below threshold" do
      assert Alerts.whale?(:trade, 10_000_000) == false
    end

    test "returns true for deposit above threshold" do
      assert Alerts.whale?(:deposit, 100_000_000) == true
    end

    test "returns true for withdrawal above threshold" do
      assert Alerts.whale?(:withdrawal, 100_000_000) == true
    end

    test "returns false for unknown type" do
      assert Alerts.whale?(:unknown, 1_000_000_000) == false
    end

    test "uses custom thresholds" do
      config = %{whale_bet_sats: 1_000_000}
      assert Alerts.whale?(:bet, 2_000_000, config) == true
    end
  end

  describe "default_thresholds/0" do
    test "returns expected thresholds" do
      thresholds = Alerts.default_thresholds()

      assert thresholds.whale_bet_sats == 10_000_000
      assert thresholds.whale_trade_sats == 50_000_000
      assert thresholds.whale_deposit_sats == 100_000_000
    end
  end
end
