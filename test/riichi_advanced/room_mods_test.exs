defmodule RiichiAdvanced.RoomModsTest do
  use ExUnit.Case, async: true

  alias RiichiAdvanced.RoomState
  alias RiichiAdvanced.RoomState.Room

  test "imports supported mods and falls back to defaults for obsolete options" do
    room = %Room{
      ruleset: "riichi",
      room_code: Ecto.UUID.generate(),
      mods: %{
        "speed" => %{
          enabled: true,
          order: 0,
          index: 0,
          config: %{
            "level" => %{"values" => [1, 4, 7], "default" => 4, :value => 7},
            "toggle" => %{"values" => [true, false], "default" => true, :value => true}
          }
        },
        "extra" => %{enabled: true, order: 0, index: 1, config: %{}}
      }
    }

    mods =
      RoomState.decode_mods(
        ~s(["removed", {"name":"speed","config":{"level":99,"toggle":false,"obsolete":1}}])
      )

    imported = RoomState.import_mods(room, mods)

    assert RoomState.get_enabled_mods(imported) == [
             %{name: "speed", config: %{"level" => 4, "toggle" => false}}
           ]

    assert RoomState.import_mods(room, ["removed"]) == room
    assert RoomState.import_mods(room, RoomState.decode_mods("{}")) == room

    assert RoomState.get_enabled_mods(RoomState.import_mods(room, RoomState.decode_mods("[]"))) ==
             []
  end

  test "a built-in preset can reference an unavailable mod" do
    room = %Room{presets: [%{"subvariants" => [], "enabled_mods" => ["removed"]}]}
    assert RoomState.set_preset(room, {0, 0}).selected_preset_ix == {0, 0}
  end
end
