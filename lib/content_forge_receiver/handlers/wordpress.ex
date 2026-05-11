defmodule ContentForgeReceiver.Handlers.WordPress do
  @moduledoc """
  Publishes content to a WordPress site via the REST API.

  ## Configuration

  Set `"platform" => "wordpress"` in the ContentForge webhook metadata and include:

  - `wp_site_url` — your WordPress site URL (e.g. `https://example.com`)
  - `wp_username` — WordPress username
  - `wp_app_password` — WordPress Application Password (generate in WP Admin → Users → Application Passwords)

  Optional:
  - `wp_publish_status` — `"publish"`, `"draft"`, `"pending"`, or `"private"` (default: `"draft"`)

  ## Overriding the HTTP Client

  For testing, you can override the HTTP client:

      def http_client, do: MyApp.MockHTTPClient

  The client must implement `ContentForgeReceiver.HTTPClient`.
  """

  @behaviour ContentForgeReceiver

  require Logger

  @http_client ContentForgeReceiver.HTTPClient

  @enforce_keys [:site_url, :username, :app_password]
  defstruct site_url: nil,
            username: nil,
            app_password: nil,
            publish_status: "draft"

  @doc """
  Convert markdown body to HTML using Earmark.

  Earmark returns `{:ok, html, warnings}` on success; warnings
  are surfaced via Logger so they show up in operator output
  without crashing the handler. A pattern of `{:ok, html, []}`
  here would crash any time Earmark emitted a parse warning
  (e.g. unclosed inline emphasis), and that surface is very
  large for user-supplied markdown.
  """
  @spec markdown_to_html(String.t()) :: String.t()
  def markdown_to_html(markdown) do
    case Earmark.as_html(markdown, gfm: true, breaks: true) do
      {:ok, html, []} ->
        html

      {:ok, html, warnings} ->
        Logger.warning(
          "WordPressHandler: Earmark emitted #{length(warnings)} warning(s); first: #{inspect(List.first(warnings))}"
        )

        html

      {:error, html, errors} ->
        Logger.error(
          "WordPressHandler: Earmark errors (#{length(errors)}): #{inspect(List.first(errors))}"
        )

        html
    end
  end

  @doc """
  Build a slug from the title: lowercase, strip accents, replace spaces with hyphens.
  """
  @spec slugify(String.t()) :: String.t()
  def slugify(title) do
    title
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9\s-]/u, "")
    |> String.trim()
    |> String.replace(~r/\s+/, "-")
    |> String.replace(~r/-+/, "-")
  end

  @impl ContentForgeReceiver
  def handle_content(title, markdown, metadata) do
    config = build_config(metadata)

    case validate_config(config) do
      :ok -> do_publish(title, markdown, config, metadata)
      {:error, reason} -> {:error, reason}
    end
  end

  # Build config from metadata fields set by ContentForge
  defp build_config(metadata) do
    %__MODULE__{
      site_url: metadata["wp_site_url"],
      username: metadata["wp_username"],
      app_password: metadata["wp_app_password"],
      publish_status: metadata["wp_publish_status"] || "draft"
    }
  end

  defp validate_config(%__MODULE__{} = config) do
    with {:ok, _} <- not_blank(config.site_url, "wp_site_url"),
         {:ok, _} <- not_blank(config.username, "wp_username"),
         {:ok, _} <- not_blank(config.app_password, "wp_app_password") do
      :ok
    end
  end

  defp not_blank(nil, field), do: {:error, "missing required field: #{field}"}
  defp not_blank("", field), do: {:error, "missing required field: #{field}"}
  defp not_blank(val, _field), do: {:ok, val}

  defp do_publish(title, markdown, config, metadata) do
    slug = slugify(title)
    html = markdown_to_html(markdown)

    body = %{
      "title" => title,
      "content" => html,
      "slug" => slug,
      "status" => config.publish_status
    }

    api_url = "#{trim_trailing_slash(config.site_url)}/wp-json/wp/v2/posts"
    auth = Base.encode64("#{config.username}:#{config.app_password}")

    headers = [
      {"Content-Type", "application/json"},
      {"Authorization", "Basic #{auth}"}
    ]

    client = metadata["http_client"] || @http_client

    case client.post(api_url, body, headers) do
      {:ok, %{status: status, body: response}} when status in 200..201 ->
        post_url = response["link"] || response["guid"] || response["url"] || ""
        Logger.info("WordPressHandler: published #{slug}, URL: #{post_url}")
        :ok

      {:ok, %{status: status, body: body}} ->
        msg = extract_wp_error(body, status)
        Logger.error("WordPressHandler: publish failed #{status}: #{msg}")
        {:error, "WordPress #{status}: #{msg}"}

      {:error, reason} ->
        Logger.error("WordPressHandler: HTTP error: #{inspect(reason)}")
        {:error, "WordPress HTTP error: #{inspect(reason)}"}
    end
  end

  defp trim_trailing_slash(url) do
    String.replace(url, ~r{/+$}, "")
  end

  defp extract_wp_error(body, status) when is_map(body) do
    msg =
      cond do
        is_map(body["data"]) -> body["data"]["message"] || inspect(body["data"])
        is_binary(body["message"]) -> body["message"]
        true -> inspect(body)
      end

    "[#{status}] #{msg}"
  end

  defp extract_wp_error(body, status) when is_binary(body) do
    "[#{status}] #{String.slice(body, 0, 300)}"
  end

  defp extract_wp_error(_, status), do: "[#{status}] unknown error"

  @doc """
  Override the HTTP client module for testing.
  """
  @spec http_client() :: module()
  def http_client, do: @http_client
end
