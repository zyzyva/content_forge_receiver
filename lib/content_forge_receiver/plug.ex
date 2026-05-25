defmodule ContentForgeReceiver.Plug do
  @moduledoc """
  Plug that receives ContentForge webhook deliveries.

  Verifies the HMAC signature, fetches the markdown from R2, and calls
  `handle_content/3` on the configured handler module.

  ## Options

    - `:handler` (required) — module implementing the `ContentForgeReceiver` behaviour.
      Use `ContentForgeReceiver.Handlers.CMSRouter` to route to different handlers
      based on the `platform` field in the payload metadata.
    - `:secret` — HMAC secret configured on the webhook in ContentForge (optional)
    - `:path` — path to mount at (default: `"/content_forge/webhook"`)
    - `:require_secret` — when `true`, returns 503 if `:secret` is nil (default: `false`)
    - `:product_slugs` — list of allowed product_slug values, or nil to accept any (default: `nil`)
  """

  @behaviour Plug

  require Logger

  alias ContentForgeReceiver.HMAC

  @default_path "/content_forge/webhook"

  @impl Plug
  def init(opts) do
    handler = Keyword.fetch!(opts, :handler)
    secret = Keyword.get(opts, :secret)
    path = Keyword.get(opts, :path, @default_path)
    require_secret = Keyword.get(opts, :require_secret, false)
    product_slugs = Keyword.get(opts, :product_slugs)

    %{
      handler: handler,
      secret: secret,
      path: path,
      require_secret: require_secret,
      product_slugs: product_slugs
    }
  end

  @impl Plug
  def call(%Plug.Conn{request_path: path} = conn, %{path: path} = opts) do
    if opts.require_secret and is_nil(opts.secret) do
      Logger.warning("ContentForgeReceiver: secret required but not configured, returning 503")
      send_resp(conn, 503, "webhook receiver not configured")
    else
      conn
      |> read_body_cached()
      |> handle_request(opts)
    end
  end

  def call(conn, _opts), do: conn

  defp handle_request({:ok, body, conn}, opts) do
    signature = Plug.Conn.get_req_header(conn, "x-hub-signature-256") |> List.first()

    if HMAC.valid?(body, opts.secret, signature) do
      process_payload(conn, body, opts.handler, opts.product_slugs)
    else
      Logger.warning("ContentForgeReceiver: invalid HMAC signature, rejecting delivery")
      send_resp(conn, 401, "invalid signature")
    end
  end

  defp handle_request({:error, reason}, conn) do
    Logger.error("ContentForgeReceiver: failed to read body: #{inspect(reason)}")
    send_resp(conn, 400, "bad request")
  end

  defp process_payload(conn, body, handler, product_slugs) do
    with {:ok, payload} <- JSON.decode(body),
         :ok <- check_product_slug(payload, product_slugs, conn),
         {:ok, title} <- fetch_field(payload, "title"),
         {:ok, r2_url} <- fetch_field(payload, "r2_url"),
         {:ok, markdown} <- fetch_markdown(r2_url) do
      metadata = Map.drop(payload, ["title", "r2_url"])

      case handler.handle_content(title, markdown, metadata) do
        :ok ->
          send_resp(conn, 200, "ok")

        {:error, {:unknown_platform, platform}} ->
          # Permanent config error (the receiver has no handler
          # mapping for this platform value). 422 stops ContentForge
          # from retrying on a misconfiguration that will never
          # succeed; the moduledoc on `CMSRouter` documents this
          # contract.
          Logger.warning(
            "ContentForgeReceiver: unknown platform \"#{inspect(platform)}\", returning 422"
          )

          send_resp(conn, 422, "unknown platform")

        {:error, reason} ->
          Logger.error("ContentForgeReceiver: handler returned error: #{inspect(reason)}")
          send_resp(conn, 500, "handler error")
      end
    else
      {:forbidden, conn} ->
        conn

      {:error, reason} ->
        Logger.error("ContentForgeReceiver: #{inspect(reason)}")
        send_resp(conn, 422, "unprocessable")
    end
  end

  defp check_product_slug(_payload, nil, _conn), do: :ok

  defp check_product_slug(payload, allowed_slugs, conn) do
    slug = Map.get(payload, "product_slug")

    if slug in allowed_slugs do
      :ok
    else
      Logger.warning("ContentForgeReceiver: product_slug #{inspect(slug)} not authorized")
      {:forbidden, send_resp(conn, 403, "product not authorized")}
    end
  end

  defp fetch_field(map, key) do
    case Map.fetch(map, key) do
      {:ok, value} -> {:ok, value}
      :error -> {:error, "missing field: #{key}"}
    end
  end

  defp fetch_markdown(url) do
    fetcher = Application.get_env(:content_forge_receiver, :markdown_fetcher, &default_get/1)

    case fetcher.(url) do
      {:ok, %{status: 200, body: body}} when is_binary(body) ->
        {:ok, body}

      {:ok, %{status: status}} ->
        {:error, "R2 fetch returned #{status}"}

      {:error, reason} ->
        {:error, "R2 fetch failed: #{inspect(reason)}"}
    end
  end

  defp default_get(url), do: Req.get(url)

  # Reads the body and caches it in conn so it can be inspected and re-read.
  defp read_body_cached(conn) do
    case Plug.Conn.read_body(conn) do
      {:ok, body, conn} -> {:ok, body, conn}
      {:more, _partial, conn} -> {:error, :body_too_large, conn}
      {:error, reason} -> {:error, reason}
    end
  end

  defp send_resp(conn, status, body) do
    conn
    |> Plug.Conn.put_resp_content_type("text/plain")
    |> Plug.Conn.send_resp(status, body)
    |> Plug.Conn.halt()
  end
end
