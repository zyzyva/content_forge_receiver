defmodule ContentForgeReceiver.Handlers.Generic do
  @moduledoc """
  Passthrough handler that forwards content to any HTTP webhook endpoint.

  ## Configuration

  Set `"platform" => "generic"` in the ContentForge webhook metadata and include:

  - `generic_webhook_url` — the full URL to POST content to
  - `generic_auth_type` — `"bearer"`, `"basic"`, or omitted for no auth

  Optional:
  - `generic_bearer_token` — token for Bearer auth
  - `generic_basic_username` / `generic_basic_password` — for Basic auth
  - `generic_headers` — JSON object of extra headers to add

  ## Payload format

  The handler POSTs a JSON body:

      {
        "title": "...",
        "content": "...",  // raw markdown
        "metadata": { ... } // filtered metadata (no auth keys)
      }

  ## ContentForge configuration

  In ContentForge, add to your blog publishing webhook metadata per receiver.
  """

  @behaviour ContentForgeReceiver

  require Logger

  @http_client ContentForgeReceiver.HTTPClient

  @type auth_type :: :bearer | :basic | :none

  defstruct webhook_url: nil,
            auth_type: :none,
            bearer_token: nil,
            basic_username: nil,
            basic_password: nil,
            extra_headers: %{}

  @impl ContentForgeReceiver
  def handle_content(title, markdown, metadata) do
    config = build_config(metadata)

    case validate_config(config) do
      :ok -> do_publish(title, markdown, metadata, config)
      {:error, reason} -> {:error, reason}
    end
  end

  defp build_config(metadata) do
    extra_headers =
      case metadata["generic_headers"] do
        val when is_binary(val) ->
          case JSON.decode(val) do
            {:ok, headers} when is_map(headers) -> headers
            _ -> %{}
          end

        val when is_map(val) ->
          val

        _ ->
          %{}
      end

    %__MODULE__{
      webhook_url: metadata["generic_webhook_url"],
      auth_type: parse_auth_type(metadata["generic_auth_type"]),
      bearer_token: metadata["generic_bearer_token"],
      basic_username: metadata["generic_basic_username"],
      basic_password: metadata["generic_basic_password"],
      extra_headers: extra_headers
    }
  end

  defp parse_auth_type("bearer"), do: :bearer
  defp parse_auth_type("basic"), do: :basic
  defp parse_auth_type(_), do: :none

  defp validate_config(%__MODULE__{} = config) do
    with {:ok, _} <- not_blank(config.webhook_url, "generic_webhook_url") do
      :ok
    end
  end

  defp not_blank(nil, field), do: {:error, "missing required field: #{field}"}
  defp not_blank("", field), do: {:error, "missing required field: #{field}"}
  defp not_blank(val, _field), do: {:ok, val}

  defp do_publish(title, markdown, metadata, config) do
    # Strip platform-specific + transport-specific keys from
    # metadata before including in payload. `extra_headers` are
    # transport concerns: they get attached to the outbound HTTP
    # request in `build_headers/1`. Including them in the JSON
    # body's metadata as well duplicates header values into the
    # body (and could leak header-valued data downstream).
    filtered_metadata =
      Map.drop(metadata, [
        "platform",
        "generic_webhook_url",
        "generic_auth_type",
        "generic_bearer_token",
        "generic_basic_username",
        "generic_basic_password",
        "generic_headers"
      ])

    payload = %{
      "title" => title,
      "content" => markdown,
      "metadata" => filtered_metadata
    }

    body = Jason.encode!(payload)

    headers = build_headers(config)

    client = metadata["http_client"] || @http_client

    case client.post(config.webhook_url, body, headers) do
      {:ok, %{status: status}} when status in 200..299 ->
        Logger.info("GenericHandler: delivered to #{config.webhook_url}, status #{status}")
        :ok

      {:ok, %{status: status, body: body}} ->
        msg =
          cond do
            is_map(body) and is_binary(body["error"]) -> body["error"]
            is_binary(body) -> String.slice(body, 0, 300)
            true -> inspect(body)
          end

        Logger.error("GenericHandler: delivery failed #{status}: #{msg}")
        {:error, "Generic webhook #{status}: #{msg}"}

      {:error, reason} ->
        Logger.error("GenericHandler: HTTP error: #{inspect(reason)}")
        {:error, "Generic webhook HTTP error: #{inspect(reason)}"}
    end
  end

  defp build_headers(%__MODULE__{} = config) do
    base = [{"Content-Type", "application/json"}]

    auth_header =
      cond do
        config.auth_type == :bearer and config.bearer_token ->
          [{"Authorization", "Bearer #{config.bearer_token}"}]

        config.auth_type == :basic and config.basic_username ->
          creds = Base.encode64("#{config.basic_username}:#{config.basic_password}")
          [{"Authorization", "Basic #{creds}"}]

        true ->
          []
      end

    base ++ auth_header ++ Map.to_list(config.extra_headers)
  end
end
