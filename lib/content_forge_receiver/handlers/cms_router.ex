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
  | `"ghost"` | `Ghost` | `ghost_api_url`, `ghost_api_key` |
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

    handler = handler_for(platform)

    if is_atom(handler) and handler != nil do
      Logger.info("CMSRouter: routing to #{inspect(handler)} for platform \"#{platform}\"")
      apply(handler, :handle_content, [title, markdown, metadata])
    else
      Logger.warning("CMSRouter: no handler for platform \"#{platform}\"")
      {:error, {:unknown_platform, platform}}
    end
  end

  @doc """
  Returns the handler module for a given platform string.
  Override this function to add custom platform support or swap implementations.
  """
  @spec handler_for(platform()) :: module() | nil
  def handler_for("wordpress"), do: ContentForgeReceiver.Handlers.WordPress
  def handler_for("ghost"), do: ContentForgeReceiver.Handlers.Ghost
  def handler_for("generic"), do: ContentForgeReceiver.Handlers.Generic
  def handler_for(_), do: nil
end