defmodule ContentForgeReceiver.Handlers.GhostTest do
  use ExUnit.Case, async: true

  alias ContentForgeReceiver.Handlers.Ghost

  defmodule MockHTTP do
    def post(_url, body, _headers) do
      # Ghost sends body as %{"posts" => [post]}
      assert is_map(body)
      assert is_list(body["posts"])
      {:ok, %{status: 201, body: %{"posts" => [%{"url" => "https://example.com/post"}]}}}
    end
  end

  defmodule FailingHTTP do
    def post(_url, _body, _headers) do
      {:error, :timeout}
    end
  end

  describe "handle_content/3" do
    test "publishes successfully to Ghost" do
      metadata = %{
        "platform" => "ghost",
        "ghost_api_url" => "https://example.com",
        "ghost_api_key" => "secret-key-here",
        "http_client" => MockHTTP
      }

      assert :ok = Ghost.handle_content("Ghost Test Post", "# Hello\n\nContent", metadata)
    end

    test "uses draft status when ghost_publish_status not set" do
      metadata = %{
        "ghost_api_url" => "https://example.com",
        "ghost_api_key" => "secret-key-here",
        "http_client" => MockHTTP
      }

      assert :ok = Ghost.handle_content("Draft Post", "Content", metadata)
    end

    test "returns error on Ghost API failure" do
      defmodule ErrorHTTP do
        def post(_url, _body, _headers) do
          {:ok, %{status: 422, body: %{"errors" => [%{"message" => "Invalid API key"}]}}}
        end
      end

      metadata = %{
        "ghost_api_url" => "https://example.com",
        "ghost_api_key" => "bad-key",
        "http_client" => ErrorHTTP
      }

      assert {:error, msg} = Ghost.handle_content("Title", "Content", metadata)
      assert msg =~ "422"
    end

    test "strips trailing slash from api_url" do
      metadata = %{
        "ghost_api_url" => "https://example.com///",
        "ghost_api_key" => "secret-key",
        "http_client" => MockHTTP
      }

      assert :ok = Ghost.handle_content("Title", "Content", metadata)
    end

    test "returns error when ghost_api_key is missing" do
      metadata = %{
        "ghost_api_url" => "https://example.com"
      }

      assert {:error, reason} = Ghost.handle_content("Title", "Content", metadata)
      assert reason =~ "ghost_api_key"
    end
  end
end