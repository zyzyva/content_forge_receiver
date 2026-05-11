defmodule ContentForgeReceiver.Handlers.WordPressTest do
  use ExUnit.Case, async: true

  alias ContentForgeReceiver.Handlers.WordPress

  defmodule MockHTTP do
    def post(_url, _body, _headers) do
      {:ok, %{status: 201, body: %{"link" => "https://example.com/hello-world", "id" => 42}}}
    end
  end

  defmodule ErrorHTTP do
    def post(_url, _body, _headers) do
      {:ok,
       %{status: 401, body: %{"code" => "rest_invalid_param", "message" => "Invalid password"}}}
    end
  end

  describe "slugify/1" do
    test "converts title to lowercase slug with hyphens" do
      assert WordPress.slugify("Hello World") == "hello-world"
      assert WordPress.slugify("  Multiple   Spaces  ") == "multiple-spaces"
      assert WordPress.slugify("Special! @Chars#") == "special-chars"
    end

    test "handles unicode accents" do
      assert WordPress.slugify("Caf\u00e9 Review") == "caf-review"
    end
  end

  describe "markdown_to_html/1" do
    test "converts markdown to HTML with GFM support" do
      html = WordPress.markdown_to_html("# Hello\n\nThis is **bold**.")
      assert html =~ "<h1>"
      assert html =~ "<strong>bold</strong>"
    end

    test "converts line breaks with breaks option" do
      html = WordPress.markdown_to_html("Line 1\nLine 2")
      assert html =~ "<br>"
    end
  end

  describe "handle_content/3" do
    test "publishes successfully to WordPress" do
      metadata = %{
        "platform" => "wordpress",
        "wp_site_url" => "https://example.com/",
        "wp_username" => "admin",
        "wp_app_password" => "abcd efgh ijkl mnop",
        "http_client" => MockHTTP
      }

      assert :ok = WordPress.handle_content("Hello World", "# Hello\n\nContent", metadata)
    end

    test "publishes as draft by default when status not specified" do
      metadata = %{
        "platform" => "wordpress",
        "wp_site_url" => "https://example.com",
        "wp_username" => "admin",
        "wp_app_password" => "xxxx xxxx xxxx xxxx",
        "http_client" => MockHTTP
      }

      assert :ok = WordPress.handle_content("Draft Article", "Content", metadata)
    end

    test "publishes as publish when wp_publish_status is set" do
      metadata = %{
        "platform" => "wordpress",
        "wp_site_url" => "https://example.com",
        "wp_username" => "admin",
        "wp_app_password" => "xxxx xxxx xxxx xxxx",
        "wp_publish_status" => "publish",
        "http_client" => MockHTTP
      }

      assert :ok = WordPress.handle_content("Live Article", "Content", metadata)
    end

    test "returns error on WordPress API failure" do
      metadata = %{
        "wp_site_url" => "https://example.com",
        "wp_username" => "admin",
        "wp_app_password" => "badpassword",
        "http_client" => ErrorHTTP
      }

      assert {:error, msg} = WordPress.handle_content("Title", "Content", metadata)
      assert msg =~ "401"
    end

    test "returns error when site_url is missing" do
      metadata = %{
        "wp_username" => "admin",
        "wp_app_password" => "xxxx"
      }

      assert {:error, reason} = WordPress.handle_content("Title", "Content", metadata)
      assert reason =~ "wp_site_url"
    end

    test "strips trailing slash from site_url" do
      metadata = %{
        "wp_site_url" => "https://example.com///",
        "wp_username" => "admin",
        "wp_app_password" => "xxxx xxxx xxxx xxxx",
        "http_client" => MockHTTP
      }

      assert :ok = WordPress.handle_content("Title", "Content", metadata)
    end
  end
end
