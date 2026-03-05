defmodule Social.Alerts do
  @moduledoc """
  Alert generation for significant activities.

  Whale alerts, rekt notifications, milestones.

  ## Thresholds

  Default whale thresholds:
  - Bets: 10,000,000 sats (0.1 BTC)
  - Trades: 50,000,000 sats (0.5 BTC)
  - Deposits/Withdrawals: 100,000,000 sats (1 BTC)

  ## Usage

      alias Social.Events.{ActivityOccurred, WhaleAlert}

      activity = %ActivityOccurred{
        type: :trade,
        pubkey_hash: "abc123",
        pseudonym: "SwiftWolf",
        amount_sats: 100_000_000,
        metadata: %{market: "BTCUSD"},
        timestamp: DateTime.utc_now()
      }

      case Social.Alerts.handle(activity) do
        {:ok, [%WhaleAlert{}]} -> broadcast_whale_alert()
        {:ok, []} -> :ok  # Below threshold
      end
  """

  alias Social.Events.{ActivityOccurred, RektAlert, WhaleAlert}

  @default_thresholds %{
    whale_bet_sats: 10_000_000,
    whale_trade_sats: 50_000_000,
    whale_deposit_sats: 100_000_000
  }

  # ─────────────────────────────────────────────────────────────
  # Handle
  # ─────────────────────────────────────────────────────────────

  @doc """
  Checks if activity should trigger an alert.

  ## Parameters

  - `event` - ActivityOccurred event
  - `config` - Optional threshold overrides

  ## Returns

  - `{:ok, [WhaleAlert]}` - If above threshold
  - `{:ok, []}` - If below threshold (no alert)

  ## Examples

      iex> activity = %Social.Events.ActivityOccurred{
      ...>   type: :trade,
      ...>   pubkey_hash: "abc123",
      ...>   pseudonym: "SwiftWolf",
      ...>   amount_sats: 100_000_000,
      ...>   metadata: %{},
      ...>   timestamp: DateTime.utc_now()
      ...> }
      iex> {:ok, [alert]} = Social.Alerts.handle(activity)
      iex> alert.pseudonym
      "SwiftWolf"
  """
  @spec handle(ActivityOccurred.t(), map()) :: {:ok, [WhaleAlert.t() | RektAlert.t()]}
  def handle(%ActivityOccurred{} = event, config \\ %{}) do
    thresholds = Map.merge(@default_thresholds, config)

    case check_threshold(event, thresholds) do
      {:whale, formatted} ->
        {:ok,
         [
           %WhaleAlert{
             type: event.type,
             pseudonym: event.pseudonym,
             amount_sats: event.amount_sats,
             formatted_amount: formatted,
             timestamp: event.timestamp,
             version: 1
           }
         ]}

      :below_threshold ->
        {:ok, []}
    end
  end

  # ─────────────────────────────────────────────────────────────
  # REKT Alerts
  # ─────────────────────────────────────────────────────────────

  @doc """
  Creates a rekt alert for liquidation.

  ## Parameters

  - `data` - Map with :pseudonym, :loss_sats, :market, :side, :timestamp

  ## Returns

  - `{:ok, [RektAlert]}`

  ## Examples

      iex> {:ok, [alert]} = Social.Alerts.rekt(%{
      ...>   pseudonym: "SwiftWolf",
      ...>   loss_sats: 500_000,
      ...>   market: "BTCUSD",
      ...>   side: :long,
      ...>   timestamp: DateTime.utc_now()
      ...> })
      iex> alert.pseudonym
      "SwiftWolf"
  """
  @spec rekt(map()) :: {:ok, [RektAlert.t()]}
  def rekt(data) do
    {:ok,
     [
       %RektAlert{
         pseudonym: data.pseudonym,
         loss_sats: data.loss_sats,
         market: data.market,
         side: data.side,
         timestamp: data.timestamp,
         version: 1
       }
     ]}
  end

  # ─────────────────────────────────────────────────────────────
  # Threshold Checking
  # ─────────────────────────────────────────────────────────────

  @doc """
  Checks if an amount is above the whale threshold for a given type.

  ## Examples

      iex> Social.Alerts.whale?(:bet, 15_000_000)
      true

      iex> Social.Alerts.whale?(:bet, 5_000_000)
      false
  """
  @spec whale?(atom(), non_neg_integer(), map()) :: boolean()
  def whale?(type, amount_sats, config \\ %{}) do
    thresholds = Map.merge(@default_thresholds, config)

    case type do
      :bet -> amount_sats >= thresholds.whale_bet_sats
      :trade -> amount_sats >= thresholds.whale_trade_sats
      type when type in [:deposit, :withdrawal] -> amount_sats >= thresholds.whale_deposit_sats
      _ -> false
    end
  end

  @doc """
  Returns the default whale thresholds.
  """
  @spec default_thresholds() :: map()
  def default_thresholds, do: @default_thresholds

  # ─────────────────────────────────────────────────────────────
  # Private Functions
  # ─────────────────────────────────────────────────────────────

  defp check_threshold(%{type: :bet, amount_sats: amount}, thresholds) do
    if amount >= thresholds.whale_bet_sats do
      {:whale, format_amount(amount)}
    else
      :below_threshold
    end
  end

  defp check_threshold(%{type: :trade, amount_sats: amount}, thresholds) do
    if amount >= thresholds.whale_trade_sats do
      {:whale, format_amount(amount)}
    else
      :below_threshold
    end
  end

  defp check_threshold(%{type: type, amount_sats: amount}, thresholds)
       when type in [:deposit, :withdrawal] do
    if amount >= thresholds.whale_deposit_sats do
      {:whale, format_amount(amount)}
    else
      :below_threshold
    end
  end

  defp check_threshold(_event, _thresholds), do: :below_threshold

  defp format_amount(sats) when sats >= 100_000_000 do
    "#{Float.round(sats / 100_000_000, 2)} BTC"
  end

  defp format_amount(sats), do: "#{div(sats, 1_000_000)}M sats"
end
