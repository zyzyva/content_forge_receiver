defmodule ContentForgeReceiverTest do
  use ExUnit.Case

  test "defines handle_content/3 callback" do
    assert function_exported?(ContentForgeReceiver, :behaviour_info, 1)
    callbacks = ContentForgeReceiver.behaviour_info(:callbacks)
    assert {:handle_content, 3} in callbacks
  end
end
