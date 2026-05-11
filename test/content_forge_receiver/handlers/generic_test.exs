defmodule ContentForgeReceiver.Handlers.GenericTest do
  use ExUnit.Case, async: false

  alias ContentForgeReceiver.Handlers.Generic

  defmodule MockHTTP do
    def post(url, body, headers) do
      send(self(), {:post_called, url, body, headers})
      {:ok, %{status: 200, body: %{"success" => true}}}
    end
  end

  describe "handle_content/3" do
    test "posts with no auth by default" do
      metadata = %{
        "platform" => "generic",
        "generic_webhook_url" => "https://hook.example.com/endpoint",
        "http_client" => MockHTTP
      }

      assert :ok = Generic.handle_content("Test Title", "## Markdown content", metadata)

      assert_receive {:post_called, url, body, headers}
      assert url == "https://hook.example.com/endpoint"
      assert is_binary(body)
      assert is_list(headers)
      refute List.keyfind(headers, "Authorization", 0)
    end

    test "posts with bearer token when auth_type is bearer" do
      metadata = %{
        "generic_webhook_url" => "https://hook.example.com/endpoint",
        "generic_auth_type" => "bearer",
        "generic_bearer_token" => "my-secret-token",
        "http_client" => MockHTTP
      }

      assert :ok = Generic.handle_content("Title", "Content", metadata)

      assert_receive {:post_called, _, _, headers}
      assert {"Authorization", "Bearer my-secret-token"} in headers
    end

    test "posts with basic auth when auth_type is basic" do
      metadata = %{
        "generic_webhook_url" => "https://hook.example.com/endpoint",
        "generic_auth_type" => "basic",
        "generic_basic_username" => "user",
        "generic_basic_password" => "pass123",
        "http_client" => MockHTTP
      }

      assert :ok = Generic.handle_content("Title", "Content", metadata)

      assert_receive {:post_called, _, _, headers}

      assert {"Authorization", <<"Basic ", _::binary>>} =
               List.keyfind(headers, "Authorization", 0)
    end

    test "sends title, content, and filtered metadata" do
      metadata = %{
        "generic_webhook_url" => "https://hook.example.com/endpoint",
        "generic_auth_type" => "bearer",
        "generic_bearer_token" => "secret",
        "generic_headers" => "{\"X-Custom\":\"value\"}",
        "product_slug" => "my-product",
        "platform" => "generic",
        "http_client" => MockHTTP
      }

      assert :ok = Generic.handle_content("Title", "Content", metadata)

      assert_receive {:post_called, _, body, headers}
      assert is_binary(body)
      assert body =~ "Title"
      assert body =~ "Content"
      assert body =~ "my-product"
      refute body =~ "secret"
      refute body =~ "endpoint"
      assert {"X-Custom", "value"} in headers
    end

    test "parses JSON-encoded extra headers" do
      metadata = %{
        "generic_webhook_url" => "https://hook.example.com/endpoint",
        "generic_headers" => "{\"X-Source\":\"content-forge\",\"X-Version\":\"1\"}",
        "http_client" => MockHTTP
      }

      assert :ok = Generic.handle_content("Title", "Content", metadata)

      assert_receive {:post_called, _, _, headers}
      assert {"X-Source", "content-forge"} in headers
      assert {"X-Version", "1"} in headers
    end

    test "extra_headers do not leak into the JSON body's metadata" do
      metadata = %{
        "generic_webhook_url" => "https://hook.example.com/endpoint",
        "generic_headers" => "{\"X-Source\":\"content-forge\",\"X-Version\":\"1\"}",
        "product_slug" => "my-product",
        "http_client" => MockHTTP
      }

      assert :ok = Generic.handle_content("Title", "Content", metadata)

      assert_receive {:post_called, _, body, headers}
      decoded = Jason.decode!(body)

      # Headers reach the wire as HTTP headers...
      assert {"X-Source", "content-forge"} in headers
      assert {"X-Version", "1"} in headers

      # ...and only as HTTP headers; the body's metadata stays
      # clean of header keys / values.
      refute Map.has_key?(decoded["metadata"], "X-Source")
      refute Map.has_key?(decoded["metadata"], "X-Version")
      refute Map.has_key?(decoded["metadata"], "generic_headers")

      # Sanity: legitimate metadata keys still flow through.
      assert decoded["metadata"]["product_slug"] == "my-product"
    end

    test "returns error on HTTP failure" do
      defmodule FailHTTP do
        def post(_url, _body, _headers) do
          {:ok, %{status: 404, body: %{"error" => "Not found"}}}
        end
      end

      metadata = %{
        "generic_webhook_url" => "https://hook.example.com/endpoint",
        "http_client" => FailHTTP
      }

      assert {:error, msg} = Generic.handle_content("Title", "Content", metadata)
      assert msg =~ "404" or msg =~ "Not found"
    end

    test "returns error on network error" do
      defmodule NetErrorHTTP do
        def post(_url, _body, _headers) do
          {:error, :econnrefused}
        end
      end

      metadata = %{
        "generic_webhook_url" => "https://hook.example.com/endpoint",
        "http_client" => NetErrorHTTP
      }

      assert {:error, msg} = Generic.handle_content("Title", "Content", metadata)
      assert msg =~ "econnrefused"
    end

    test "returns error when webhook_url is missing" do
      metadata = %{}

      assert {:error, reason} = Generic.handle_content("Title", "Content", metadata)
      assert reason =~ "generic_webhook_url"
    end
  end
end
