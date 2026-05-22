defmodule ContentForgeReceiver.Handlers.CMSRouterTest do
  use ExUnit.Case, async: true

  alias ContentForgeReceiver.Handlers.CMSRouter

  defmodule MockHTTP do
    def post(_url, _body, _headers) do
      {:ok, %{status: 200, body: %{"id" => 42, "link" => "https://example.com/post"}}}
    end
  end

  describe "handle_content/3" do
    test "routes to WordPress handler for wordpress platform" do
      metadata = %{
        "platform" => "wordpress",
        "wp_site_url" => "https://example.com",
        "wp_username" => "admin",
        "wp_app_password" => "xxxx xxxx xxxx xxxx",
        "http_client" => MockHTTP
      }

      assert :ok = CMSRouter.handle_content("Test Post", "# Hello", metadata)
    end

    test "routes to Generic handler for generic platform" do
      metadata = %{
        "platform" => "generic",
        "generic_webhook_url" => "https://hook.example.com/endpoint",
        "http_client" => MockHTTP
      }

      assert :ok = CMSRouter.handle_content("Generic Post", "# Hello", metadata)
    end

    test "routes to Substack handler for substack platform" do
      metadata = %{
        "platform" => "substack",
        "substack_publication_url" => "https://yoursubstack.substack.com",
        "substack_session_cookie" => "abc",
        "http_client" => MockHTTP
      }

      assert :ok = CMSRouter.handle_content("Substack Post", "# Hello", metadata)
    end

    test "returns error for unknown platform" do
      metadata = %{
        "platform" => "unknown_cms"
      }

      assert {:error, {:unknown_platform, "unknown_cms"}} =
               CMSRouter.handle_content("Title", "Content", metadata)
    end

    test "returns error when platform is not specified" do
      assert {:error, {:unknown_platform, nil}} =
               CMSRouter.handle_content("Title", "Content", %{})
    end

    test "handler_for/1 returns correct module for each platform" do
      assert CMSRouter.handler_for("wordpress") == ContentForgeReceiver.Handlers.WordPress
      assert CMSRouter.handler_for("substack") == ContentForgeReceiver.Handlers.Substack
      assert CMSRouter.handler_for("generic") == ContentForgeReceiver.Handlers.Generic
      assert CMSRouter.handler_for("unknown") == nil
    end
  end
end
