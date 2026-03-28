defmodule ContentForgeReceiver.HMACTest do
  use ExUnit.Case, async: true

  alias ContentForgeReceiver.HMAC

  @secret "test_secret"
  @body ~s({"title":"Test","r2_url":"https://example.com/test.md"})

  defp sign(body, secret) do
    mac = :crypto.mac(:hmac, :sha256, secret, body) |> Base.encode16(case: :lower)
    "sha256=#{mac}"
  end

  test "valid? returns true for correct signature" do
    assert HMAC.valid?(@body, @secret, sign(@body, @secret))
  end

  test "valid? returns false for wrong secret" do
    refute HMAC.valid?(@body, @secret, sign(@body, "wrong_secret"))
  end

  test "valid? returns false for tampered body" do
    refute HMAC.valid?("tampered", @secret, sign(@body, @secret))
  end

  test "valid? returns false for missing sha256= prefix" do
    mac = :crypto.mac(:hmac, :sha256, @secret, @body) |> Base.encode16(case: :lower)
    refute HMAC.valid?(@body, @secret, mac)
  end

  test "valid? returns true when no secret configured (nil secret)" do
    assert HMAC.valid?(@body, nil, nil)
  end

  test "valid? returns true when no signature header and no secret" do
    assert HMAC.valid?(@body, nil, nil)
  end

  test "valid? returns false when secret configured but no header" do
    refute HMAC.valid?(@body, @secret, nil)
  end
end
