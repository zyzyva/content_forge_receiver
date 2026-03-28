defmodule ContentForgeReceiver.HMAC do
  @moduledoc false

  @doc """
  Returns true if the X-Hub-Signature-256 header matches the expected
  HMAC-SHA256 of the raw request body using the given secret.

  Always returns true when secret is nil (webhook registered without a secret).
  """
  @spec valid?(binary(), binary() | nil, String.t() | nil) :: boolean()
  def valid?(_body, nil, _header), do: true
  def valid?(_body, _secret, nil), do: false

  def valid?(body, secret, "sha256=" <> signature) do
    expected =
      :crypto.mac(:hmac, :sha256, secret, body)
      |> Base.encode16(case: :lower)

    Plug.Crypto.secure_compare(expected, signature)
  end

  def valid?(_body, _secret, _header), do: false
end
