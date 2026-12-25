defmodule RiichiAdvanced.WaitPreviewTest do
  use ExUnit.Case, async: true

  alias Phoenix.LiveView.Socket
  alias RiichiAdvanced.{GameState, TestUtils, Utils}
  alias RiichiAdvanced.GameState.{Conditions, Rules}
  alias RiichiAdvancedWeb.GameLive
  alias RiichiAdvancedWeb.GameLive.InteractionState

  @two_sided ~w(7z 7z 7z 4s 5s 6s 2p 3p 4p 7p 8p 6z 6z)
  @one_shanten ~w(1p 2p 3p 4s 5s 6s 7z 7z 7z 1s 2s 5p 6p)

  for ruleset <- ["riichi", "sanma"] do
    test "#{ruleset} waits count public indicators and keep red tiles separate" do
      state = game(unquote(ruleset), @two_sided, "6p")
      assert counts(state, "6p") == %{:"6p" => 3, :"9p" => 4}
      assert counts(state, "8p") == %{:"0p" => 1, :"5p" => 3, :"8p" => 3}

      hidden = put_in(state.players.south.draw, [:"9p"])
      assert counts(hidden, "6p") == counts(state, "6p")

      revealed = %{hidden | revealed_tiles: [-6], dead_wall: List.replace_at(state.dead_wall, -6, :"9p")}
      assert counts(revealed, "6p") == %{:"6p" => 3, :"9p" => 3}

      kan = put_in(state.players.south.calls, [{"ankan", [:"1x", :"5p", :"5p", :"1x"]}])
      assert counts(kan, "8p") == %{:"0p" => 0, :"5p" => 0, :"8p" => 3}
    end
  end

  test "one-shanten cuts with improving draws are marked, then tenpai cuts take priority" do
    state = game("sanma", @one_shanten, "2z")
    assert {:one_shanten, indices} = candidates(state)
    assert index(state, "2z") in indices
    assert %{:"0p" => 1, :"3s" => 4} = Map.new(GameState.get_visible_effective_draws(query(state, "2z")),
      fn {tile, count, _} -> {tile, count} end)

    state = game("sanma", @two_sided, "6p")
    assert {:tenpai, indices} = candidates(state)
    assert index(state, "6p") in indices
  end

  test "historic face-up discards label the candidate without executing a discard" do
    state = game("riichi", @two_sided, "6p")
    state = put_in(state.players.east.discards, [:"9p"])
    query = query(state, "6p")
    waits = GameState.get_visible_waits(query)

    assert GameState.get_visible_wait_labels(query, waits) ==
      [{:"6p", 3, "Furiten"}, {:"9p", 4, "Furiten"}]
    assert state.players.east.pond == []
  end

  test "the same historical wait also blocks robbing a kan" do
    state = game("riichi", @two_sided, "1z")
    call = %{action: :call, seat: :south, from: :west, call_name: "kakan", called_tile: :"6p", other_tiles: [:"6p", :"6p", :"6p"]}
    state = %{state | turn: :south, actions: [call]}
    state = put_in(state.players.east.draw, [])
    state = put_in(state.players.south.status, MapSet.new(~w(kan can_chankan)))
    state = put_in(state.players.south.calls, [{"kakan", List.duplicate(:"6p", 4)}])
    condition = Rules.get(state.rules_ref, "buttons")["chankan"]["show_when"]

    assert Conditions.check_cnf_condition(state, condition, %{seat: :east})
    refute Conditions.check_cnf_condition(put_in(state.players.east.discards, [:"9p"]), condition, %{seat: :east})
  end

  test "an older request for the same tile cannot replace the current preview" do
    state = game("riichi", @two_sided, "6p")
    socket = %Socket{view: GameLive, assigns: %{
      __changed__: %{}, state: state, seat: :east, viewer: :east,
      interaction_state: %InteractionState{}, wait_assist_enabled: true,
      wait_configuration: GameState.wait_configuration(state.rules_ref),
      wait_request: nil, wait_preview: nil
    }}

    select = fn socket, face ->
      {:noreply, selected} = GameLive.handle_event("play_tile", %{"index" => to_string(index(state, face))}, socket)
      selected
    end

    first = select.(socket, "6p")
    current = first |> select.("8p") |> select.("6p")
    old_id = first.assigns.wait_request.id
    id = current.assigns.wait_request.id
    assert old_id != id
    assert {:noreply, ^current} =
      GameLive.handle_async({:wait_preview, old_id}, {:ok, [{:"9p", 1, nil}]}, current)

    assert {:noreply, visible} =
      GameLive.handle_async({:wait_preview, id}, {:ok, [{:"9p", 4, nil}]}, current)
    assert visible.assigns.wait_preview == [{:"9p", 4, nil}]
  end

  test "score replies from an earlier click cannot reopen or overwrite the same wait" do
    current = make_ref()
    socket = %Socket{view: GameLive, assigns: %{
      __changed__: %{}, wait_request: %{score: %{id: current, tile: :"9p", result: nil}}
    }}

    assert {:noreply, ^socket} =
      GameLive.handle_async({:wait_score, make_ref()}, {:ok, :unsupported}, socket)

    result = %{ron: :furiten, tsumo: %{points: 2000}}
    assert {:noreply, visible} = GameLive.handle_async({:wait_score, current}, {:ok, result}, socket)
    assert visible.assigns.wait_request.score.result == result

    closed = put_in(visible.assigns.wait_request.score, nil)
    assert {:noreply, ^closed} = GameLive.handle_async({:wait_score, current}, {:ok, result}, closed)
  end

  defp game(ruleset, hand, draw) do
    config = Jason.encode!(%{
      "starting_hand" => %{"east" => hand},
      "starting_draws" => [draw],
      "starting_dead_wall" => ~w(1z 4z 5z 2s 8s 9m 9s 1p 8p)
    })
    %{game_state_pid: game} = TestUtils.initialize_test_state(ruleset, ["dora"], [], config)
    on_exit(fn -> GenServer.cast(game, :terminate_game) end)
    %{GenServer.call(game, :get_state) | revealed_tiles: []}
  end

  defp index(state, face) do
    player = state.players.east
    Enum.find_index(player.hand ++ player.draw, &(Utils.strip_attrs(&1) == Utils.to_tile(face)))
  end

  defp query(state, face) do
    configuration = GameState.wait_configuration(state.rules_ref)
    GameState.wait_snapshot(state, :east, :east, index(state, face), configuration, :discard)
  end

  defp counts(state, face) do
    state
    |> query(face)
    |> GameState.get_visible_waits()
    |> Map.new(fn {tile, count, _} -> {tile, count} end)
  end

  defp candidates(state) do
    state
    |> GameState.discard_candidate_snapshot(:east, GameState.wait_configuration(state.rules_ref))
    |> GameState.discard_candidates()
  end
end
