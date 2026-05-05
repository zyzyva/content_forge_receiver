defmodule ContentForgeReceiver.Handlers.Ghost do
  @moduledoc """
  Publishes content to a Ghost CMS site via the Content API v5.

  ## Configuration

  Set `"platform" => "ghost"` in the ContentForge webhook metadata and include:

  - `ghost_api_url` — your Ghost site URL (e.g. `https://example.com`)
  - `ghost_api_key` — Content API key from Ghost Admin → Integrations

  Optional:
  - `ghost_publish_status` — `"draft"`, `"published"`, or `"scheduled"` (default: `"draft"`)

  Ghost API docs: https://ghost.org/docs/content-api/
  """

  @behaviour ContentForgeReceiver

  require Logger

  @http_client ContentForgeReceiver.HTTPClient

  @enforce_keys [:api_url, :api_key]
  defstruct api_url: nil,
            api_key: nil,
            publish_status: "draft"

  @impl ContentForgeReceiver
  def handle_content(title, markdown, metadata) do
    config = build_config(metadata)

    case validate_config(config) do
      :ok -> do_publish(title, markdown, config, metadata)
      {:error, reason} -> {:error, reason}
    end
  end

  defp build_config(metadata) do
    %__MODULE__{
      api_url: metadata["ghost_api_url"],
      api_key: metadata["ghost_api_key"],
      publish_status: metadata["ghost_publish_status"] || "draft"
    }
  end

  defp validate_config(%__MODULE__{} = config) do
    with {:ok, _} <- not_blank(config.api_url, "ghost_api_url"),
         {:ok, _} <- not_blank(config.api_key, "ghost_api_key") do
      :ok
    end
  end

  defp not_blank(nil, field), do: {:error, "missing required field: #{field}"}
  defp not_blank("", field), do: {:error, "missing required field: #{field}"}
  defp not_blank(val, _field), do: {:ok, val}

  defp do_publish(title, markdown, config, metadata) do
    # Ghost expects mobiledoc format; we send HTML which Ghost accepts
    html = to_html_content(markdown)
    slug = slugify(title)

    body = %{
      "posts" => [
        %{
          "title" => title,
          "html" => html,
          "slug" => slug,
          "status" => config.publish_status
        }
      ]
    }

    api_url = "#{trim_trailing_slash(config.api_url)}/ghost/api/admin/posts/"
    headers = [{"Content-Type", "application/json"}]

    # Ghost Content API uses key as query param for admin endpoints
    url_with_key = "#{api_url}?key=#{config.api_key}"

    client = metadata["http_client"] || @http_client
    case client.post(url_with_key, body, headers) do
      {:ok, %{status: status, body: response}} when status in 200..201 ->
        posts = response["posts"] || []
        first = List.first(posts)
        post_url = first && (first["url"] || first["canonical_url"] || "")
        Logger.info("GhostHandler: published #{slug}, URL: #{post_url}")
        :ok

      {:ok, %{status: status, body: body}} ->
        msg = extract_ghost_error(body, status)
        Logger.error("GhostHandler: publish failed #{status}: #{msg}")
        {:error, "Ghost #{status}: #{msg}"}

      {:error, reason} ->
        Logger.error("GhostHandler: HTTP error: #{inspect(reason)}")
        {:error, "Ghost HTTP error: #{inspect(reason)}"}
    end
  end

  defp to_html_content(markdown) do
    {:ok, html, []} = Earmark.as_html(markdown, gfm: true, breaks: true)
    html
  end

  defp slugify(title) do
    title
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9\s-]/u, "")
    |> String.trim()
    |> String.replace(~r/\s+/, "-")
    |> String.replace(~r/-+/, "-")
  end

  defp trim_trailing_slash(url) do
    String.replace(url, ~r{/+$}, "")
  end

  defp extract_ghost_error(body, status) when is_map(body) do
    errors = body["errors"] || []
    first_error = List.first(errors)
    msg = if is_map(first_error), do: first_error["message"] || inspect(first_error), else: inspect(body)
    "[#{status}] #{msg}"
  end

  defp extract_ghost_error(body, status) when is_binary(body) do
    "[#{status}] #{String.slice(body, 0, 300)}"
  end

  defp extract_ghost_error(_, status), do: "[#{status}] unknown error"
end