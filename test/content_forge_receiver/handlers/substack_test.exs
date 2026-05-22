defmodule ContentForgeReceiver.Handlers.SubstackTest do
  use ExUnit.Case, async: true

  alias ContentForgeReceiver.Handlers.Substack

  defmodule MockHTTPCreateOnly do
    def post(url, _body, _headers) do
      cond do
        String.ends_with?(url, "/api/v1/drafts") ->
          {:ok, %{status: 200, body: %{"id" => 12_345, "draft_title" => "Hello"}}}

        true ->
          flunk("unexpected url: #{url}")
      end
    end
  end

  defmodule MockHTTPCreateAndPublish do
    def post(url, _body, _headers) do
      cond do
        String.ends_with?(url, "/api/v1/drafts") ->
          send(self(), :draft_created)
          {:ok, %{status: 200, body: %{"id" => 12_345}}}

        String.ends_with?(url, "/publish") ->
          send(self(), :publish_called)
          {:ok, %{status: 200, body: %{"id" => 12_345, "is_published" => true}}}

        true ->
          flunk("unexpected url: #{url}")
      end
    end
  end

  defmodule MockHTTPCreateFails do
    def post(_url, _body, _headers) do
      {:ok, %{status: 401, body: %{"error" => "unauthorized session"}}}
    end
  end

  defmodule MockHTTPPublishFails do
    def post(url, _body, _headers) do
      cond do
        String.ends_with?(url, "/api/v1/drafts") ->
          {:ok, %{status: 200, body: %{"id" => 12_345}}}

        String.ends_with?(url, "/publish") ->
          {:ok, %{status: 500, body: %{"message" => "internal error"}}}

        true ->
          flunk("unexpected url: #{url}")
      end
    end
  end

  defmodule MockHTTPMissingDraftId do
    def post(_url, _body, _headers) do
      {:ok, %{status: 200, body: %{"draft_title" => "Hello"}}}
    end
  end

  describe "markdown_to_prosemirror/1" do
    test "converts each non-empty line to a node" do
      doc = Substack.markdown_to_prosemirror("Hello\n\nWorld")
      assert doc["type"] == "doc"
      assert length(doc["content"]) == 2
      assert Enum.at(doc["content"], 0)["type"] == "paragraph"
      assert Enum.at(doc["content"], 1)["type"] == "paragraph"
    end

    test "treats heading lines as heading nodes with the correct level" do
      doc = Substack.markdown_to_prosemirror("# H1\n## H2\n### H3\n#### H4\nBody")

      levels =
        doc["content"]
        |> Enum.map(fn node -> {node["type"], get_in(node, ["attrs", "level"])} end)

      assert levels == [
               {"heading", 1},
               {"heading", 2},
               {"heading", 3},
               {"heading", 4},
               {"paragraph", nil}
             ]
    end

    test "skips empty and whitespace-only lines" do
      doc = Substack.markdown_to_prosemirror("A\n\n   \n\nB")
      assert length(doc["content"]) == 2
    end

    test "preserves the literal heading text" do
      doc = Substack.markdown_to_prosemirror("# Big idea")
      [heading] = doc["content"]
      [%{"text" => text}] = heading["content"]
      assert text == "Big idea"
    end
  end

  describe "handle_content/3 - validation" do
    test "returns error when publication_url is missing" do
      metadata = %{
        "platform" => "substack",
        "substack_session_cookie" => "abc",
        "http_client" => MockHTTPCreateOnly
      }

      assert {:error, "missing required field: substack_publication_url"} =
               Substack.handle_content("Title", "Body", metadata)
    end

    test "returns error when session_cookie is missing" do
      metadata = %{
        "platform" => "substack",
        "substack_publication_url" => "https://yoursubstack.substack.com",
        "http_client" => MockHTTPCreateOnly
      }

      assert {:error, "missing required field: substack_session_cookie"} =
               Substack.handle_content("Title", "Body", metadata)
    end

    test "returns error when publication_url is empty" do
      metadata = %{
        "platform" => "substack",
        "substack_publication_url" => "",
        "substack_session_cookie" => "abc",
        "http_client" => MockHTTPCreateOnly
      }

      assert {:error, "missing required field: substack_publication_url"} =
               Substack.handle_content("Title", "Body", metadata)
    end
  end

  describe "handle_content/3 - draft only (default)" do
    test "creates a draft and does NOT publish when publish_immediately is unset" do
      metadata = %{
        "platform" => "substack",
        "substack_publication_url" => "https://yoursubstack.substack.com",
        "substack_session_cookie" => "abc",
        "http_client" => MockHTTPCreateAndPublish
      }

      assert :ok = Substack.handle_content("Hello", "Body", metadata)
      assert_received :draft_created
      refute_received :publish_called
    end

    test "creates a draft and does NOT publish when publish_immediately is false" do
      metadata = %{
        "platform" => "substack",
        "substack_publication_url" => "https://yoursubstack.substack.com",
        "substack_session_cookie" => "abc",
        "substack_publish_immediately" => false,
        "http_client" => MockHTTPCreateAndPublish
      }

      assert :ok = Substack.handle_content("Hello", "Body", metadata)
      assert_received :draft_created
      refute_received :publish_called
    end
  end

  describe "handle_content/3 - publish_immediately" do
    test "creates a draft AND publishes when publish_immediately is true" do
      metadata = %{
        "platform" => "substack",
        "substack_publication_url" => "https://yoursubstack.substack.com",
        "substack_session_cookie" => "abc",
        "substack_publish_immediately" => true,
        "http_client" => MockHTTPCreateAndPublish
      }

      assert :ok = Substack.handle_content("Hello", "Body", metadata)
      assert_received :draft_created
      assert_received :publish_called
    end

    test "returns error when draft create response is missing the id" do
      metadata = %{
        "platform" => "substack",
        "substack_publication_url" => "https://yoursubstack.substack.com",
        "substack_session_cookie" => "abc",
        "substack_publish_immediately" => true,
        "http_client" => MockHTTPMissingDraftId
      }

      assert {:error, "Substack: missing draft_id in create response"} =
               Substack.handle_content("Hello", "Body", metadata)
    end
  end

  describe "handle_content/3 - error paths" do
    test "surfaces draft-create failure with status + message" do
      metadata = %{
        "platform" => "substack",
        "substack_publication_url" => "https://yoursubstack.substack.com",
        "substack_session_cookie" => "abc",
        "http_client" => MockHTTPCreateFails
      }

      assert {:error, msg} = Substack.handle_content("Hello", "Body", metadata)
      assert msg =~ "Substack 401"
      assert msg =~ "unauthorized session"
    end

    test "surfaces publish failure with status + message" do
      metadata = %{
        "platform" => "substack",
        "substack_publication_url" => "https://yoursubstack.substack.com",
        "substack_session_cookie" => "abc",
        "substack_publish_immediately" => true,
        "http_client" => MockHTTPPublishFails
      }

      assert {:error, msg} = Substack.handle_content("Hello", "Body", metadata)
      assert msg =~ "Substack publish 500"
      assert msg =~ "internal error"
    end
  end
end
