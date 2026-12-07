defmodule RiichiAdvanced.WaitScoreTest do
  use ExUnit.Case, async: true

  alias RiichiAdvanced.{GameState, ModLoader, Utils}
  alias RiichiAdvanced.GameState.{Game, Kyoku, Log, Player, Rules}
  alias RiichiAdvanced.ModLoader.ModState

  @pinfu ~w(2p 2p 3p 3p 4p 4p 4s 5s 6s 5s 5s 6p 7p)
  @pairs ~w(2p 2p 4p 4p 8p 8p 1s 1s 5s 5s 7s 7s 3z)
  @only_tsumo ~w(1p 2p 3p 4p 5p 6p 7s 8s 6z 6z 2m 3m 4m)

  test "ordinary payments agree with native scoring for each seat and the sanma loss options" do
    riichi = game("riichi")
    sanma = game("sanma")
    half_loss = game("sanma", [%{name: "sanma_no_tsumo_loss", config: %{method: "half"}}])

    for {state, seat, ron, tsumo} <- [
          {riichi, :east, 5800, 7800},
          {riichi, :south, 3900, 5200},
          {sanma, :south, 3900, 3900},
          {half_loss, :south, 3900, 5180}
        ] do
      state = hand(state, seat, @pinfu)
      score = check_native(state, seat, :"8p")
      assert %{ron: %{fu: 30, points: ^ron}, tsumo: %{fu: 20, points: ^tsumo}} = score
      assert {"Pinfu", [1, "Han"]} in score.ron.yaku
    end
  end

  test "closed hands, open yakuhai, mangan and yakuman use the native yaku and fu" do
    base = game("riichi")
    pairs = hand(base, :south, @pairs)
    assert %{ron: %{fu: 25}} = check_native(pairs, :south, :"3z")

    open = hand(base, :east, ~w(7z 7z 7z 2p 3p 4p 6s 7s 1z 1z), [{"pon", [:"8m", :"8m", :"8m"]}])
    assert {"Chun", [1, "Han"]} in check_native(open, :east, :"8s").ron.yaku

    mangan = update_in(pairs.players.south.status, &MapSet.put(&1, "riichi"))

    mangan = %{
      mangan
      | revealed_tiles: [-6],
        dead_wall: List.replace_at(mangan.dead_wall, -6, :"1p")
    }

    assert %{ron: %{points: 8000, total: [5, "Han"]}} = check_native(mangan, :south, :"3z")

    yakuman = hand(base, :east, ~w(5z 5z 5z 6z 6z 6z 7z 7z 7z 1m 1m 1m 2m))
    assert %{ron: %{points: 144_000, total: [3, "★"]}} = check_native(yakuman, :east, :"2m")
  end

  test "bonus tiles cannot supply a yaku and furiten only blocks ron" do
    base = game("riichi")
    state = hand(base, :east, @only_tsumo)

    state = %{
      state
      | revealed_tiles: [-6],
        dead_wall: List.replace_at(state.dead_wall, -6, :"8s")
    }

    assert %{ron: :no_yaku, tsumo: %{yaku: [{"Tsumo", _}, {"Dora", _}]}} =
             score(state, :east, :"9s")

    furiten = put_in(state.players.east.discards, [:"9s"])
    assert %{ron: :furiten, tsumo: %{points: _}} = score(furiten, :east, :"9s")
    temporary = update_in(state.players.east.status, &MapSet.put(&1, "furiten"))
    assert %{ron: :furiten, tsumo: %{points: _}} = score(temporary, :east, :"9s")

    open = hand(state, :east, Enum.take(@only_tsumo, 10), [{"chii", [:"2m", :"3m", :"4m"]}])
    assert %{ron: :no_yaku, tsumo: :no_yaku} = score(open, :east, :"9s")

    two_han = game("riichi", [%{name: "lib/min_han", config: %{min: 2, han: "Han"}}])

    assert %{ron: :no_yaku, tsumo: :below_minimum} =
             score(hand(two_han, :east, @only_tsumo), :east, :"9s")
  end

  test "the score snapshot uses public dora, aka, nuki and only completed riichi" do
    base = game("sanma") |> hand(:east, @pinfu, [{"flower", [:"4z"]}])

    state = %{
      base
      | revealed_tiles: [-10],
        dead_wall: List.replace_at(base.dead_wall, -10, :"4p")
    }

    state = put_in(state.players.east.status, MapSet.new(["riichi"]))
    estimate = check_native(state, :east, :"0p")

    assert Enum.all?(~w(Riichi Dora Aka Nukidora), fn name ->
             List.keymember?(estimate.ron.yaku, name, 0)
           end)

    hidden = put_in(state.players.south.hand, List.duplicate(:"8p", 13))

    hidden = %{
      hidden
      | wall: Enum.reverse(hidden.wall),
        dead_wall: List.replace_at(hidden.dead_wall, -9, :"4p")
    }

    assert snapshot(state, :east) == snapshot(hidden, :east)
    assert estimate == score(hidden, :east, :"0p")

    unconfirmed =
      put_in(
        hidden.players.east.status,
        MapSet.new(~w(riichi just_reached ippatsu kan first_turn))
      )

    hypothetical = score(unconfirmed, :east, :"0p")

    refute Enum.any?(hypothetical.tsumo.yaku, fn {name, _} ->
             name in ~w(Riichi Ippatsu Rinshan Ura Tenhou)
           end)

    assert hypothetical ==
             score(
               state |> put_in([Access.key(:players), :east, Access.key(:status)], MapSet.new()),
               :east,
               :"0p"
             )

    assert :unsupported == score(%{state | config: "set max_rounds, 4"}, :east, :"0p")
    with_pao = put_in(state.players.south.status, MapSet.new(["pao"]))
    assert %{ron: %{points: nil, yaku: yaku}} = score(with_pao, :east, :"0p")
    assert yaku == estimate.ron.yaku
  end

  defp game(ruleset, extra \\ []) do
    source = ModState.load_ruleset(ruleset)
    {:ok, base} = Rules.load_rules(ModState.extract_json(source), ruleset)
    replacements = Enum.map(extra, &ModLoader.get_mod_name/1)

    mods =
      Enum.reject(
        Rules.get(base, "default_mods", []),
        &(ModLoader.get_mod_name(&1) in replacements)
      ) ++
        extra

    {:ok, rules} =
      Rules.load_rules(ModState.extract_json(ModState.prepend_mods(source, mods)), ruleset)

    seats = Rules.available_seats(rules)
    {:ok, mutex} = Mutex.start_link()

    %Game{
      rules_ref: rules,
      ruleset: ruleset,
      mods: mods,
      available_seats: seats,
      players: Map.new(seats, &{&1, %Player{}}),
      mutex: mutex,
      room_code: Ecto.UUID.generate(),
      log_loading_mode: true,
      log_seeking_mode: true
    }
    |> Log.init_log()
    |> GameState.initialize_new_round()
    |> then(&%{&1 | revealed_tiles: [], dead_wall: List.duplicate(:"1x", length(&1.dead_wall))})
  end

  defp hand(state, seat, tiles, calls \\ []) do
    GameState.update_player(state, seat, fn player ->
      %{
        player
        | hand: Enum.map(tiles, &Utils.to_tile/1),
          draw: [],
          calls: calls,
          status: MapSet.new(),
          discards: []
      }
    end)
  end

  defp snapshot(state, seat) do
    GameState.wait_snapshot(
      state,
      seat,
      seat,
      nil,
      GameState.wait_configuration(state.rules_ref),
      :current
    )
  end

  defp score(state, seat, tile) do
    snapshot(state, seat) |> GameState.get_visible_wait_score(tile)
  end

  defp check_native(state, seat, tile) do
    query = snapshot(state, seat)

    assert Enum.any?(GameState.get_visible_waits(query), fn {face, _, _} ->
             Utils.strip_attrs(face) == tile
           end)

    {preview, {:messages, []}} =
      Task.async(fn ->
        preview = GameState.get_visible_wait_score(query, tile)
        {preview, Process.info(self(), :messages)}
      end)
      |> Task.await()

    payer = Utils.get_prev_player_turn(seat, state.available_seats)

    ron =
      %{state | turn: payer, actions: [%{action: :discard, seat: payer, tile: tile}]}
      |> GameState.update_player(payer, &%{&1 | pond: [tile], discards: [tile]})

    tsumo =
      %{state | turn: seat}
      |> GameState.update_action(payer, :discard, %{tile: :"1x"})
      |> GameState.update_winning_tile(seat, :draw, fn _ -> tile end)

    for {method, game, source, key} <- [
          {:ron, ron, :discard, "ron"},
          {:tsumo, tsumo, :draw, "tsumo"}
        ] do
      winner = Kyoku.calculate_winner_details_v2(game, seat, source, key).winners[seat]

      assert preview[method] == %{
               yaku: winner.yaku,
               total: winner.total_points,
               fu: winner.minipoints,
               points: winner.displayed_score
             }
    end

    preview
  end
end
