defmodule ContentForgeReceiver.HTTPClient do
  @moduledoc """
  HTTP client behaviour and default implementation using Req.

  Override `http_client/0` in your handler to use a different client
  (e.g. for testing with Mox).
  """

  @callback post(String.t(), body :: map() | binary(), keyword()) ::
              {:ok, map()} | {:error, term()}

  @default_http_client ContentForgeReceiver.HTTPClient.ReqImpl

  @doc """
  Returns the HTTP client module to use. Override in your handler to mock.
  """
  @spec http_client() :: module()
  def http_client, do: @default_http_client

  defmodule ReqImpl do
    @moduledoc false
    @behaviour ContentForgeReceiver.HTTPClient

    @impl true
    def post(url, body, headers) when is_map(body) do
      Req.post(url, json: body, headers: headers, timeout: 30_000)
    end

    def post(url, body, headers) when is_binary(body) do
      Req.post(url, body: body, headers: headers, timeout: 30_000)
    end
  end
end
