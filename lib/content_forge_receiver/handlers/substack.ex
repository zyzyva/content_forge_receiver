defmodule ContentForgeReceiver.Handlers.Substack do
  @moduledoc """
  Publishes content to a Substack publication via Substack's
  internal API at `https://<publication>.substack.com/api/v1/...`.

  Substack has no official public API; this handler calls the
  endpoints the Substack web app uses. They are stable enough
  for typical publishing flows but may break when Substack
  ships UI changes. Treat the adapter as best-effort and verify
  in the Substack web UI after each first integration run.

  ## Configuration

  Set `"platform" => "substack"` in the ContentForge webhook
  metadata and include:

  - `substack_publication_url` - your publication's root URL,
    e.g. `https://yoursubstack.substack.com`
  - `substack_session_cookie` - the value of the `connect.sid`
    cookie from a logged-in browser session. Copy from your
    browser dev tools (Application -> Cookies) while signed in
    on the Substack web app.

  Optional:

  - `substack_subtitle` - subtitle shown under the post title
  - `substack_audience` - `"everyone"` (default), `"founding"`,
    or `"only_paid"`
  - `substack_publish_immediately` - boolean, default `false`.
    When `false` the post is created as a draft for human
    review in the Substack web UI. When `true` the draft is
    immediately published and the email blast goes out to
    subscribers. The default is deliberately conservative
    because publishing pushes an email blast that cannot be
    undone.

  ## Markdown to ProseMirror conversion

  Substack stores posts as ProseMirror JSON. This handler does
  a minimal block-level conversion: each non-empty line becomes
  a node, with `#` / `##` / `###` / `####` recognized as
  heading nodes and everything else treated as a paragraph.
  Inline markdown (bold, italic, links, images, code spans) is
  passed through as plain text. Operators who want richer
  formatting should polish the draft in the Substack web UI
  before publishing - which is exactly the workflow the
  `substack_publish_immediately: false` default supports.
  """

  @behaviour ContentForgeReceiver

  require Logger

  @http_client ContentForgeReceiver.HTTPClient

  @enforce_keys [:publication_url, :session_cookie]
  defstruct publication_url: nil,
            session_cookie: nil,
            subtitle: nil,
            audience: "everyone",
            publish_immediately: false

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
      publication_url: metadata["substack_publication_url"],
      session_cookie: metadata["substack_session_cookie"],
      subtitle: metadata["substack_subtitle"],
      audience: metadata["substack_audience"] || "everyone",
      publish_immediately: metadata["substack_publish_immediately"] == true
    }
  end

  defp validate_config(%__MODULE__{} = config) do
    with {:ok, _} <- not_blank(config.publication_url, "substack_publication_url"),
         {:ok, _} <- not_blank(config.session_cookie, "substack_session_cookie") do
      :ok
    end
  end

  defp not_blank(nil, field), do: {:error, "missing required field: #{field}"}
  defp not_blank("", field), do: {:error, "missing required field: #{field}"}
  defp not_blank(val, _field), do: {:ok, val}

  defp do_publish(title, markdown, config, metadata) do
    body_doc = markdown_to_prosemirror(markdown)

    payload = %{
      "draft_title" => title,
      "draft_subtitle" => config.subtitle || "",
      "draft_body" => JSON.encode!(body_doc),
      "audience" => config.audience,
      "type" => "newsletter"
    }

    draft_url = "#{trim_trailing_slash(config.publication_url)}/api/v1/drafts"
    headers = build_headers(config)
    client = metadata["http_client"] || @http_client

    case client.post(draft_url, payload, headers) do
      {:ok, %{status: status, body: response}} when status in 200..201 ->
        draft_id = extract_draft_id(response)
        Logger.info("SubstackHandler: created draft id=#{inspect(draft_id)} title=#{title}")
        maybe_publish(config, draft_id, client, headers)

      {:ok, %{status: status, body: body}} ->
        msg = extract_error(body, status)
        Logger.error("SubstackHandler: draft create failed #{status}: #{msg}")
        {:error, "Substack #{status}: #{msg}"}

      {:error, reason} ->
        Logger.error("SubstackHandler: HTTP error: #{inspect(reason)}")
        {:error, "Substack HTTP error: #{inspect(reason)}"}
    end
  end

  defp maybe_publish(%__MODULE__{publish_immediately: false}, _draft_id, _, _), do: :ok

  defp maybe_publish(%__MODULE__{publish_immediately: true}, nil, _, _) do
    Logger.error("SubstackHandler: publish_immediately requested but no draft_id in response")
    {:error, "Substack: missing draft_id in create response"}
  end

  defp maybe_publish(%__MODULE__{publish_immediately: true} = config, draft_id, client, headers) do
    publish_url =
      "#{trim_trailing_slash(config.publication_url)}/api/v1/drafts/#{draft_id}/publish"

    case client.post(publish_url, %{"send" => true}, headers) do
      {:ok, %{status: status}} when status in 200..201 ->
        Logger.info("SubstackHandler: published draft #{draft_id}")
        :ok

      {:ok, %{status: status, body: body}} ->
        msg = extract_error(body, status)
        Logger.error("SubstackHandler: publish failed #{status}: #{msg}")
        {:error, "Substack publish #{status}: #{msg}"}

      {:error, reason} ->
        Logger.error("SubstackHandler: publish HTTP error: #{inspect(reason)}")
        {:error, "Substack publish HTTP error: #{inspect(reason)}"}
    end
  end

  defp extract_draft_id(%{"id" => id}) when not is_nil(id), do: id
  defp extract_draft_id(%{"draft_id" => id}) when not is_nil(id), do: id
  defp extract_draft_id(_), do: nil

  defp build_headers(%__MODULE__{} = config) do
    [
      {"Content-Type", "application/json"},
      {"Cookie", "connect.sid=#{config.session_cookie}"}
    ]
  end

  defp trim_trailing_slash(url), do: String.replace(url, ~r{/+$}, "")

  defp extract_error(body, status) when is_map(body) do
    msg =
      cond do
        is_binary(body["error"]) -> body["error"]
        is_binary(body["message"]) -> body["message"]
        true -> inspect(body)
      end

    "[#{status}] #{msg}"
  end

  defp extract_error(body, status) when is_binary(body) do
    "[#{status}] #{String.slice(body, 0, 300)}"
  end

  defp extract_error(_, status), do: "[#{status}] unknown error"

  @doc """
  Convert markdown text into a minimal ProseMirror document
  suitable for Substack's draft body. Heading lines (`#` to
  `####`) become heading nodes; every other non-empty line
  becomes a paragraph. Inline markdown is not parsed; richer
  formatting should be applied in the Substack web UI after
  the draft is created.
  """
  @spec markdown_to_prosemirror(String.t()) :: map()
  def markdown_to_prosemirror(markdown) do
    content =
      markdown
      |> String.split("\n", trim: false)
      |> Enum.reject(&(String.trim(&1) == ""))
      |> Enum.map(&line_to_node/1)

    %{"type" => "doc", "content" => content}
  end

  defp line_to_node("# " <> text), do: heading_node(1, text)
  defp line_to_node("## " <> text), do: heading_node(2, text)
  defp line_to_node("### " <> text), do: heading_node(3, text)
  defp line_to_node("#### " <> text), do: heading_node(4, text)
  defp line_to_node(text), do: paragraph_node(text)

  defp heading_node(level, text) do
    %{
      "type" => "heading",
      "attrs" => %{"level" => level},
      "content" => [%{"type" => "text", "text" => text}]
    }
  end

  defp paragraph_node(text) do
    %{
      "type" => "paragraph",
      "content" => [%{"type" => "text", "text" => text}]
    }
  end

  @doc """
  Override the HTTP client module for testing.
  """
  @spec http_client() :: module()
  def http_client, do: @http_client
end
