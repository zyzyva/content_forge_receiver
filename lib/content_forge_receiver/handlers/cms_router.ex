defmodule ContentForgeReceiver.Handlers.CMSRouter do
  @moduledoc """
  Routes incoming content to the correct handler based on the `platform` field
  in the metadata delivered by ContentForge.

  ## Usage

  Wire the router as your handler in the Plug:

      plug ContentForgeReceiver.Plug,
        handler: ContentForgeReceiver.Handlers.CMSRouter,
        secret: System.get_env("CONTENT_FORGE_SECRET")

  ## Supported platforms

  | Platform | Handler | Required metadata |
  |----------|---------|-------------------|
  | `"wordpress"` | `WordPress` | `wp_site_url`, `wp_username`, `wp_app_password` |
  | `"substack"` | `Substack` | `substack_publication_url`, `substack_session_cookie` |
  | `"generic"` | `Generic` | `generic_webhook_url` |

  ## ContentForge configuration

  In ContentForge, when creating a blog webhook receiver, set the metadata
  fields that correspond to your target platform. The receiver is agnostic --
  it reads the platform from the payload and routes accordingly.

  ## Custom handlers

  Override `handler_for/1` to add custom platform mappings or swap
  implementations for existing platforms.

  ## Unknown platform

  Returns `{:error, {:unknown_platform, platform}}` for unrecognized platform values.
  The Plug will return HTTP 422 to ContentForge, which will then retry.
  """

  @behaviour ContentForgeReceiver

  require Logger

  @type platform :: String.t()

  @doc """
  Dispatches to the appropriate handler based on `metadata["platform"]`.
  """
  @impl ContentForgeReceiver
  def handle_content(title, markdown, metadata) do
    platform = metadata["platform"]
    dispatch(handler_for(platform), platform, title, markdown, metadata)
  end

  defp dispatch(nil, platform, _title, _markdown, _metadata) do
    Logger.warning("CMSRouter: no handler for platform \"#{platform}\"")
    {:error, {:unknown_platform, platform}}
  end

  defp dispatch(handler, platform, title, markdown, metadata) when is_atom(handler) do
    Logger.info("CMSRouter: routing to #{inspect(handler)} for platform \"#{platform}\"")
    handler.handle_content(title, markdown, metadata)
  end

  @doc """
  Returns the handler module for a given platform string.
  Override this function to add custom platform support or swap implementations.
  """
  @spec handler_for(platform()) :: module() | nil
  def handler_for("wordpress"), do: ContentForgeReceiver.Handlers.WordPress
  def handler_for("substack"), do: ContentForgeReceiver.Handlers.Substack
  def handler_for("generic"), do: ContentForgeReceiver.Handlers.Generic
  def handler_for(_), do: nil
end
