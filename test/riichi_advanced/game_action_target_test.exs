defmodule RiichiAdvancedWeb.GameActionTargetTest do
  use ExUnit.Case, async: true

  alias RiichiAdvanced.GameState.Player
  alias RiichiAdvanced.Utils
  alias RiichiAdvancedWeb.GameActionTarget

  setup do
    rules = :ets.new(:game_action_target_test, [:set])

    :ets.insert(
      rules,
      {"buttons",
       %{
         "pon" => %{"actions" => [["call"]]},
         "tsumo" => %{"actions" => [["win_by_draw", "tsumo"]]},
         "chankan" => %{"actions" => [["win_by_call", "ron"]]},
         "kakan" => %{
           "actions" => [["upgrade_call"]],
           "call_style" => %{"kamicha" => [["sideways", 0], "call_sideways", 1, 2]}
         }
       }}
    )

    state = %{
      game_active: true,
      visible_screen: nil,
      rules_ref: rules,
      turn: :east,
      actions: [],
      players: %{east: %Player{}, south: %Player{}}
    }

    %{state: state}
  end

  test "the current public discard keeps its index when faces repeat", %{state: state} do
    state =
      state
      |> put_in([:players, :east, Access.key(:pond)], [:"5p", :"0p", :"5p"])
      |> put_in([:players, :south, Access.key(:buttons)], ["pon", "skip"])
      |> Map.put(:actions, [%{action: :discard, seat: :east, tile: :"5p"}])

    assert GameActionTarget.for_player(state, :south) == {:east, {:discard, 2}}

    assert GameActionTarget.for_player(put_in(state.players.south.buttons, ["skip"]), :south) ==
             nil

    assert GameActionTarget.for_player(%{state | visible_screen: :winner}, :south) == nil
  end

  test "a stale or concealed discard never gets an indicator", %{state: state} do
    state =
      state
      |> put_in([:players, :south, Access.key(:buttons)], ["pon"])
      |> Map.put(:actions, [%{action: :discard, seat: :east, tile: :"5p"}])

    for pond <- [[:"0p"], [{:"5p", ["_facedown"]}], [], [{:"5p", ["_concealed"]}]] do
      assert GameActionTarget.for_player(put_in(state.players.east.pond, pond), :south) == nil
    end
  end

  test "a draw win points to the viewer's draw even following another player's discard", %{
    state: state
  } do
    state =
      state
      |> put_in([:players, :south], %Player{buttons: ["tsumo"], hand: [:"9p"], draw: [:"9p"]})
      |> Map.merge(%{
        turn: :south,
        actions: [
          %{action: :draw, seat: :south, tile: :"9p"},
          %{action: :discard, seat: :east, tile: :"1m"}
        ]
      })

    assert GameActionTarget.for_player(state, :south) == {:south, {:draw, 1}}
  end

  test "robbing an in-place upgrade points to the added tile rather than another matching face",
       %{state: state} do
    other = [{:"6z", ["_sideways"]}, :"6z", :"6z"]
    style = [["sideways", 0], "call_sideways", 1, 2]
    upgraded = Utils.style_call(style, other, :"6z")

    call = %{
      action: :call,
      seat: :east,
      call_name: "kakan",
      called_tile: :"6z",
      other_tiles: other
    }

    state =
      state
      |> put_in([:players, :east, Access.key(:calls)], [
        {"kakan", upgraded},
        {"pon", [:"5z", :"5z", :"5z"]}
      ])
      |> put_in([:players, :south, Access.key(:buttons)], ["chankan"])
      |> Map.put(:actions, [call, %{action: :discard, seat: :east, tile: :"9p"}])

    assert GameActionTarget.for_player(state, :south) == {:east, {:meld, 0, 1}}
  end
end
