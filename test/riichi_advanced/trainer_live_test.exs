defmodule RiichiAdvanced.TrainerLiveTest do
  use ExUnit.Case, async: true

  alias RiichiAdvanced.GameState
  alias RiichiAdvanced.GameState.{Game, Player, Rules}
  alias RiichiAdvanced.ModLoader.ModState
  alias RiichiAdvanced.Utils
  alias RiichiAdvancedWeb.TrainerLive

  test "a sanma question with nuki keeps its three seats and its scored winning tile" do
    source = ModState.load_ruleset("sanma")
    {:ok, base} = Rules.load_rules(ModState.extract_json(source), "sanma")

    json =
      source
      |> ModState.prepend_mods(Rules.get(base, "default_mods", []))
      |> ModState.extract_json()

    {:ok, rules_ref} = Rules.load_rules(json, "sanma")
    seats = Rules.available_seats(rules_ref)
    {:ok, mutex} = Mutex.start_link()

    state = %Game{
      ruleset: "sanma",
      room_code: Ecto.UUID.generate(),
      rules_ref: rules_ref,
      available_seats: seats,
      players: Map.new([:east, :south, :west, :north], &{&1, %Player{}}),
      mutex: mutex,
      log_loading_mode: true,
      log_seeking_mode: true
    }

    :rand.seed(:exsss, {1, 8, 15})
    result = TrainerLive.generate_new_hand(state, 13)
    winner = result.state.winners[result.seat]
    assert MapSet.new(Map.keys(result.state.players)) == MapSet.new(seats)
    assert length(result.hand) == 14

    assert Enum.any?(result.calls, fn {name, tiles} ->
             name == "flower" && Utils.strip_attrs(tiles) == [:"4z"]
           end)

    assert List.last(result.hand) == winner.winning_tile
    assert winner.displayed_score > 0
    assert GameState.get_last_discard_action(result.state).seat in (seats -- [result.seat])
  end
end
