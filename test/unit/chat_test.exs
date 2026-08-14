defmodule Social.ChatTest do
  use ExUnit.Case, async: true

  alias Social.Chat

  alias Social.Events.{
    ChatMessageDeleted,
    ChatMessageDeleteRejected,
    ChatMessageDeleteRequested,
    ChatMessageEdited,
    ChatMessageEditRejected,
    ChatMessageEditRequested,
    ChatMessageRejected,
    ChatMessageValidated
  }

  alias Social.Test.Factories

  describe "handle/2" do
    test "validates normal message" do
      event = Factories.chat_message_received(%{content: "Hello world!"})

      assert {:ok, [%ChatMessageValidated{content: "Hello world!"}]} = Chat.handle(event)
    end

    test "generates unique message id" do
      event = Factories.chat_message_received()

      {:ok, [validated1]} = Chat.handle(event)
      {:ok, [validated2]} = Chat.handle(event)

      assert validated1.id != validated2.id
      assert String.length(validated1.id) == 32
    end

    test "preserves event fields" do
      event =
        Factories.chat_message_received(%{
          pubkey_hash: "user123",
          pseudonym: "SwiftWolf",
          room: "trading"
        })

      {:ok, [validated]} = Chat.handle(event)

      assert validated.pubkey_hash == "user123"
      assert validated.pseudonym == "SwiftWolf"
      assert validated.room == "trading"
      assert validated.timestamp == event.timestamp
    end

    test "trims whitespace from content" do
      event = Factories.chat_message_received(%{content: "  Hello  "})

      {:ok, [validated]} = Chat.handle(event)

      assert validated.content == "Hello"
    end

    test "escapes HTML in content" do
      event = Factories.chat_message_received(%{content: "<script>alert('xss')</script>"})

      {:ok, [validated]} = Chat.handle(event)

      assert validated.content == "&lt;script&gt;alert(&#39;xss&#39;)&lt;/script&gt;"
    end

    test "rejects empty message" do
      event = Factories.chat_message_received(%{content: "   "})

      assert {:error, :empty, [%ChatMessageRejected{reason: :empty}]} = Chat.handle(event)
    end

    test "rejects message exceeding max length" do
      long_content = String.duplicate("a", 501)
      event = Factories.chat_message_received(%{content: long_content})

      assert {:error, :too_long, [%ChatMessageRejected{reason: :too_long}]} = Chat.handle(event)
    end

    test "length cap applies to the escaped output" do
      # 120 raw '&' chars escape to 600 chars — over the 500 cap even
      # though the raw input is only 120.
      event = Factories.chat_message_received(%{content: String.duplicate("&", 120)})

      assert {:error, :too_long, [%ChatMessageRejected{reason: :too_long}]} = Chat.handle(event)
    end

    test "rejects a future-dated message" do
      future = DateTime.add(DateTime.utc_now(), 3_600, :second)
      event = Factories.chat_message_received(%{timestamp: future})

      assert {:error, :timestamp_in_future, [%ChatMessageRejected{reason: :timestamp_in_future}]} =
               Chat.handle(event)
    end

    test "tolerates small client clock skew" do
      skewed = DateTime.add(DateTime.utc_now(), 30, :second)
      event = Factories.chat_message_received(%{timestamp: skewed})

      assert {:ok, [%ChatMessageValidated{}]} = Chat.handle(event)
    end

    test "rejects blocked content" do
      event = Factories.chat_message_received(%{content: "This is spam!"})

      assert {:error, :blocked_content, [%ChatMessageRejected{reason: :blocked_content}]} =
               Chat.handle(event)
    end

    test "rejects when rate limited" do
      event = Factories.chat_message_received()
      context = %{user_message_count: 100}

      assert {:error, :rate_limited, [%ChatMessageRejected{reason: :rate_limited}]} =
               Chat.handle(event, context)
    end

    test "accepts message just under rate limit" do
      event = Factories.chat_message_received()
      context = %{user_message_count: 9}

      assert {:ok, [%ChatMessageValidated{}]} = Chat.handle(event, context)
    end

    test "accepts message at max length" do
      content = String.duplicate("a", 500)
      event = Factories.chat_message_received(%{content: content})

      assert {:ok, [%ChatMessageValidated{}]} = Chat.handle(event)
    end

    test "uses custom config" do
      event = Factories.chat_message_received(%{content: "spam is allowed here"})

      config = %{
        max_length: 500,
        min_length: 1,
        blocked_patterns: [],
        rate_limit_messages: 10,
        rate_limit_window_seconds: 60
      }

      assert {:ok, [%ChatMessageValidated{}]} = Chat.handle(event, %{config: config})
    end
  end

  describe "edit/2" do
    test "edits message within window" do
      now = DateTime.utc_now()
      message = %{pubkey_hash: "user1", content: "Old content", timestamp: now}

      event = %ChatMessageEditRequested{
        message_id: "msg1",
        pubkey_hash: "user1",
        new_content: "New content",
        timestamp: now
      }

      {:ok, [edited]} = Chat.edit(event, %{message: message})

      assert edited.message_id == "msg1"
      assert edited.old_content == "Old content"
      assert edited.new_content == "New content"
    end

    test "rejects edit when message not found" do
      event = Factories.chat_message_edit_requested()

      assert {:error, :not_found, [%ChatMessageEditRejected{reason: :not_found}]} =
               Chat.edit(event, %{message: nil})
    end

    test "rejects edit when not owner" do
      message = %{pubkey_hash: "other_user", content: "Hello", timestamp: DateTime.utc_now()}
      event = Factories.chat_message_edit_requested(%{pubkey_hash: "user1"})

      assert {:error, :not_owner, [%ChatMessageEditRejected{reason: :not_owner}]} =
               Chat.edit(event, %{message: message})
    end

    test "rejects edit when window expired" do
      old_time = DateTime.add(DateTime.utc_now(), -400, :second)
      message = %{pubkey_hash: "user1", content: "Hello", timestamp: old_time}
      event = Factories.chat_message_edit_requested(%{pubkey_hash: "user1"})

      assert {:error, :edit_window_expired,
              [%ChatMessageEditRejected{reason: :edit_window_expired}]} =
               Chat.edit(event, %{message: message})
    end

    test "rejects edit when new content too long" do
      message = %{pubkey_hash: "user1", content: "Hello", timestamp: DateTime.utc_now()}
      long_content = String.duplicate("a", 501)

      event =
        Factories.chat_message_edit_requested(%{pubkey_hash: "user1", new_content: long_content})

      assert {:error, :too_long, [%ChatMessageEditRejected{reason: :too_long}]} =
               Chat.edit(event, %{message: message})
    end

    test "rejects edit when new content empty" do
      message = %{pubkey_hash: "user1", content: "Hello", timestamp: DateTime.utc_now()}
      event = Factories.chat_message_edit_requested(%{pubkey_hash: "user1", new_content: "   "})

      assert {:error, :empty, [%ChatMessageEditRejected{reason: :empty}]} =
               Chat.edit(event, %{message: message})
    end

    test "rejects edit into blocked content" do
      message = %{pubkey_hash: "user1", content: "totally clean", timestamp: DateTime.utc_now()}

      event =
        Factories.chat_message_edit_requested(%{
          pubkey_hash: "user1",
          new_content: "buy my scam now"
        })

      assert {:error, :blocked_content, [%ChatMessageEditRejected{reason: :blocked_content}]} =
               Chat.edit(event, %{message: message})
    end

    test "a future-dated stored message gets the standard window, not an extended one" do
      future = DateTime.add(DateTime.utc_now(), 86_400, :second)
      message = %{pubkey_hash: "user1", content: "Hello", timestamp: future}

      assert {:ok, remaining} = Chat.editable?(message, pubkey_hash: "user1")
      assert remaining <= Chat.edit_window_seconds()
    end
  end

  describe "delete/2" do
    test "deletes message within window" do
      now = DateTime.utc_now()
      message = %{pubkey_hash: "user1", timestamp: now}

      event = %ChatMessageDeleteRequested{
        message_id: "msg1",
        pubkey_hash: "user1",
        timestamp: now
      }

      {:ok, [deleted]} = Chat.delete(event, %{message: message})

      assert deleted.message_id == "msg1"
      assert deleted.pubkey_hash == "user1"
    end

    test "rejects delete when message not found" do
      event = Factories.chat_message_delete_requested()

      assert {:error, :not_found, [%ChatMessageDeleteRejected{reason: :not_found}]} =
               Chat.delete(event, %{message: nil})
    end

    test "rejects delete when not owner" do
      message = %{pubkey_hash: "other_user", timestamp: DateTime.utc_now()}
      event = Factories.chat_message_delete_requested(%{pubkey_hash: "user1"})

      assert {:error, :not_owner, [%ChatMessageDeleteRejected{reason: :not_owner}]} =
               Chat.delete(event, %{message: message})
    end

    test "rejects delete when window expired" do
      old_time = DateTime.add(DateTime.utc_now(), -700, :second)
      message = %{pubkey_hash: "user1", timestamp: old_time}
      event = Factories.chat_message_delete_requested(%{pubkey_hash: "user1"})

      assert {:error, :delete_window_expired,
              [%ChatMessageDeleteRejected{reason: :delete_window_expired}]} =
               Chat.delete(event, %{message: message})
    end
  end

  describe "editable?/2" do
    test "returns ok with remaining time for recent message" do
      message = %{pubkey_hash: "user1", timestamp: DateTime.utc_now()}

      assert {:ok, remaining} = Chat.editable?(message)
      assert remaining > 0
      assert remaining <= 300
    end

    test "returns error when not owner" do
      message = %{pubkey_hash: "user1", timestamp: DateTime.utc_now()}

      assert {:error, :not_owner} = Chat.editable?(message, pubkey_hash: "user2")
    end

    test "returns error when window expired" do
      old_time = DateTime.add(DateTime.utc_now(), -400, :second)
      message = %{pubkey_hash: "user1", timestamp: old_time}

      assert {:error, :window_expired} = Chat.editable?(message)
    end

    test "accepts custom window size" do
      old_time = DateTime.add(DateTime.utc_now(), -100, :second)
      message = %{pubkey_hash: "user1", timestamp: old_time}

      # With default 300s window, should be ok
      assert {:ok, _} = Chat.editable?(message)

      # With 50s window, should be expired
      assert {:error, :window_expired} = Chat.editable?(message, window_seconds: 50)
    end
  end

  describe "deletable?/2" do
    test "returns ok with remaining time for recent message" do
      message = %{pubkey_hash: "user1", timestamp: DateTime.utc_now()}

      assert {:ok, remaining} = Chat.deletable?(message)
      assert remaining > 0
      assert remaining <= 600
    end

    test "returns error when not owner" do
      message = %{pubkey_hash: "user1", timestamp: DateTime.utc_now()}

      assert {:error, :not_owner} = Chat.deletable?(message, pubkey_hash: "user2")
    end

    test "returns error when window expired" do
      old_time = DateTime.add(DateTime.utc_now(), -700, :second)
      message = %{pubkey_hash: "user1", timestamp: old_time}

      assert {:error, :window_expired} = Chat.deletable?(message)
    end
  end

  describe "config accessors" do
    test "default_config returns expected structure" do
      config = Chat.default_config()

      assert config.max_length == 500
      assert config.min_length == 1
      assert config.rate_limit_messages == 10
      assert is_list(config.blocked_patterns)
    end

    test "edit_window_seconds returns 300" do
      assert Chat.edit_window_seconds() == 300
    end

    test "delete_window_seconds returns 600" do
      assert Chat.delete_window_seconds() == 600
    end
  end
end
