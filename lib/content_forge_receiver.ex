defmodule ContentForgeReceiver do
  @moduledoc """
  Behaviour for handling content delivered by ContentForge.

  ## Usage

  1. Add the plug to your router:

      plug ContentForgeReceiver.Plug,
        handler: MyApp.ContentHandler,
        secret: System.get_env("CONTENT_FORGE_SECRET")

  2. Implement the behaviour in your handler module:

      defmodule MyApp.ContentHandler do
        @behaviour ContentForgeReceiver

        @impl true
        def handle_content(title, markdown, metadata) do
          # persist, render, or index the content however you like
          :ok
        end
      end
  """

  @doc """
  Called when ContentForge delivers a new piece of content.

  - `title` — article title
  - `markdown` — full markdown body fetched from R2
  - `metadata` — map with keys: `product_slug`, `timestamp`, and any extras
    ContentForge included in the webhook payload

  Return `:ok` on success or `{:error, reason}` to signal failure (the
  webhook will be retried by ContentForge on non-2xx responses).
  """
  @callback handle_content(title :: String.t(), markdown :: String.t(), metadata :: map()) ::
              :ok | {:error, term()}
end
