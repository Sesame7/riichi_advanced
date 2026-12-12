defmodule RiichiAdvancedWeb.ScoringTestLive do
  alias RiichiAdvanced.AIPlayer
  alias RiichiAdvanced.Constants
  alias RiichiAdvanced.GameState
  alias RiichiAdvanced.GameState.Actions
  alias RiichiAdvanced.GameState.Buttons
  alias RiichiAdvanced.GameState.American
  alias RiichiAdvanced.GameState.Game
  alias RiichiAdvanced.GameState.Kyoku
  alias RiichiAdvanced.GameState.Player
  alias RiichiAdvanced.GameState.Rules
  alias RiichiAdvanced.GameState.Scoring
  alias RiichiAdvanced.Match
  alias RiichiAdvanced.ModLoader
  alias RiichiAdvanced.RoomState
  alias RiichiAdvanced.Utils
  use RiichiAdvancedWeb, :live_view
  import RiichiAdvancedWeb.GameComponents
  import RiichiAdvancedWeb.Translations

  require Logger

  @generation_jobs for n <- 1..5, do: {:load_generated_hand, n}

  def mount(_params, session, socket) do
    socket = socket
    |> init_practice(session, "scoringtest")
    |> assign(loading: false, tiles: [], call_selection_ixs: [], call_buttons: %{},
      selected_call_button: nil, generated_hands: [])
    {:ok, socket}
  end

  def init_practice(socket, session, name) do
    uuid = Ecto.UUID.generate()
    state = %Game{ruleset: "riichi", room_code: "", timer: -1, game_active: true, log_loading_mode: true}
    room = %{scoring_test: true, ruleset: "riichi", mods: %{}, categories: [],
      room_code: uuid, rules_pid: nil}
    socket = assign(socket, session_id: session["session_id"], messages: [], messages_state: nil,
      config: ModLoader.default_config(), generating: false, seat: :east, state: state,
      room_state: room, ruleset: nil, rules_ref: nil, ruleset_json: "{}",
      yaku: [], yaku_list_names: [], minipoint_name: "Fu", minipoints: 0,
      hand: [], hand_length: 13, calls: [], hand_str: "")

    if connected?(socket) do
      {:ok, mutex} = Mutex.start_link(name: Utils.via_registry("mutex", name, uuid))
      {:ok, solver} = ExSMT.Solver.start_link(name: Utils.via_registry("smt_solver", name, uuid), room_code: uuid, ruleset: name)
      socket = assign(socket, :state, %{state | mutex: mutex, smt_solver: solver})
      case RiichiAdvanced.MessagesState.link_player_socket(socket.root_pid, socket.assigns.session_id) do
        %{messages_state: messages} ->
          Phoenix.PubSub.subscribe(RiichiAdvanced.PubSub, "messages:" <> socket.assigns.session_id)
          GenServer.cast(messages, :poll_messages)
          assign(socket, :messages_state, messages)
        _ -> socket
      end
    else
      socket
    end
  end

  @excluded_rulesets ["minefield", "saki", "custom"]
  def render(assigns) do
    excluded_rulesets = @excluded_rulesets
    ~H"""
    <div id="container" phx-hook="ClickListener">
      <input id="tile-numbers-checkbox" type="checkbox" class="tile-numbers-checkbox" phx-update="ignore">
      <label for="tile-numbers-checkbox" class="game-bottom-element">123</label>
      <div class="scoringtest-container">
        <input id="show-yaku" name="scoringtest-header" type="radio" phx-update="ignore">
        <input id="show-mods" name="scoringtest-header" type="radio" phx-update="ignore">
        <input id="show-config" name="scoringtest-header" type="radio" phx-update="ignore">
        <input id="show-none" name="scoringtest-header" type="radio" phx-update="ignore" phx-click="save_mods">
        <header>
          <div><%= t(@lang, "Ruleset") %></div>
          <form>
            <select name="ruleset" class="ruleset-dropdown" phx-change="switch_ruleset">
              <%= for {ruleset, name, _desc} <- Constants.available_rulesets(), ruleset not in excluded_rulesets do %>
                <%= if ruleset == @ruleset do %>
                  <option value={ruleset} selected><%= name %></option>
                <% else %>
                  <option value={ruleset}><%= name %></option>
                <% end %>
              <% end %>
            </select>
          </form>
          <label for="show-yaku"><%= t(@lang, "Vars") %></label>
          <label for="show-mods"><%= t(@lang, "Mods") %></label>
          <label for="show-config"><%= t(@lang, "Config") %></label>
          <label for="show-none"><%= t(@lang, "None") %></label>
        </header>
        <div class="hand-outer-container">
          <.live_component module={RiichiAdvancedWeb.HandSelectionComponent}
            id="scoringtest-hand"
            lang={@lang}
            ruleset={@ruleset}
            hand={@hand}
            hand_length={@hand_length}
            calls={@calls}
            call_selection_ixs={@call_selection_ixs}
            call_buttons={@call_buttons}
            selected_call_button={@selected_call_button}
            reindex_hand={&send(self(), {:reindex_hand, &1, &2})}
            tiles={@tiles} />
        </div>
        <div class="yaku-outer-container">
          <.live_component module={RiichiAdvancedWeb.YakuSelectionComponent}
            id="scoringtest-yaku"
            lang={@lang}
            ruleset={@ruleset}
            yaku={@yaku}
            yaku_list_names={@yaku_list_names}
            minipoints={@minipoints}
            minipoint_name={@minipoint_name}
            seat={@seat}
            kyoku={@state.kyoku}
            available_seats={@state.available_seats}
            pot={@state.pot}
            honba={@state.honba} />
        </div>
        <div class="mods-container">
          <.live_component module={RiichiAdvancedWeb.ModSelectionComponent}
            id="scoringtest-mods"
            lang={@lang}
            ruleset={@ruleset}
            mods={@room_state.mods}
            categories={@room_state.categories} />
        </div>
        <div class="config-container">
          <textarea name="config" phx-blur="save_config"><%= @config %></textarea>
        </div>
        <form phx-submit="submit_hand" phx-change="submit_hand" class="scoring-test-bottom-buttons">
          <input type="text" name="hand_str" value={@hand_str}>
          <%= if @generating do %>
            <button><%= t(@lang, "Generating...") %></button>
          <% else %>
            <button name="generate" type="submit" class="shrink"><%= t(@lang, "Generate") %></button>
            <button name="clear" type="submit" class="shrink"><%= t(@lang, "Clear") %></button>
          <% end %>
          <%= if @loading do %>
            <button><%= t(@lang, "Scoring...") %></button>
          <% else %>
            <button name="ron" type="submit"><%= t(@lang, "Ron") %></button>
            <button name="tsumo" type="submit"><%= t(@lang, "Tsumo") %></button>
          <% end %>
        </form>
        <.live_component module={RiichiAdvancedWeb.WinWindowComponent}
          id="win-window"
          game_state={@state}
          seat={@seat}
          lang={@lang}
          winner={Map.get(@state.winners, Enum.at(@state.winner_seats, @state.winner_index), nil)}
          timer={@state.timer}
          visible_screen={@state.visible_screen}
          />
        <.live_component module={RiichiAdvancedWeb.ScoreWindowComponent}
          id="score-window"
          seat={@seat}
          lang={@lang}
          players={@state.players}
          winners={@state.winners}
          delta_scores={@state.delta_scores}
          delta_scores_reason={@state.delta_scores_reason}
          timer={@state.timer}
          visible_screen={@state.visible_screen}
          available_seats={@state.available_seats}
          txns={@state.txns}
          kyoku={@state.kyoku}
          next_dealer={@state.next_dealer}
          rules_ref={@rules_ref}
          />
        <.live_component module={RiichiAdvancedWeb.RulesPopoverComponent} id="rules-popover" rules_text={@state.rules_text} rules_text_order={@state.rules_text_order} lang={@lang} />
      </div>
      <div class="top-right-container">
        <.menu_buttons lang={@lang} back_button={true} client_settings={@client_settings}/>
      </div>
      <.live_component module={RiichiAdvancedWeb.MessagesComponent} id="messages" messages={@messages} messages_state={@messages_state} lang={@lang} />
      <div class="ruleset">
        <div class="ruleset-text"><%= t(@lang, "Ruleset:") %></div>
        <textarea readonly><%= @ruleset_json %></textarea>
      </div>
    </div>
    """
  end

  def get_selected_yaku(yaku_assigns) do
    yaku_assigns
    |> Enum.filter(& &1.selected)
    |> Enum.group_by(& &1.list_name)
    |> Enum.flat_map(fn {_list_name, yaku} -> Enum.map(yaku, &{&1.name, [&1.value, &1.value_name]}) end)
  end
  
  def switch_to_ruleset(socket, ruleset) do
    room = %{socket.assigns.room_state | ruleset: ruleset, mods: %{}}
    assign(socket, :room_state, RoomState.start_update_rules_task(room))
  end

  def load_default_mods(socket, ruleset, rules_ref) do
    defaults = Rules.get(rules_ref, "default_mods", [])
    {mods, categories} = Rules.parse_available_mods(Rules.get(rules_ref, "available_mods", []), defaults)
    room = socket.assigns.room_state
    if room[:rules_ref], do: :ets.delete(room.rules_ref)
    room = Map.merge(room, %{ruleset: ruleset, mods: mods, categories: categories, rules_ref: rules_ref, rules_pid: nil})
    assign(socket, ruleset: ruleset, room_state: RoomState.start_update_rules_task(room))
  end

  def load_scoring_rules(socket, source, default_fu) do
    ruleset = Rules.get(source, :ruleset)
    json = Rules.get(source, :ruleset_json)
    |> JQ.query_string_with_string!(ModLoader.convert_to_jq(socket.assigns.config))
    :ets.delete(source)
    {:ok, rules_ref} = Rules.load_rules(json, ruleset)
    if socket.assigns.rules_ref, do: :ets.delete(socket.assigns.rules_ref)

    seats = Rules.available_seats(rules_ref)
    state = %{socket.assigns.state | ruleset: ruleset, rules_ref: rules_ref,
      available_seats: seats, rules_text: %{}, rules_text_order: [],
      players: Map.new(seats, &{&1, %Player{}}), marking: Map.new(seats, &{&1, []})}
    |> Actions.trigger_event("after_initialization", %{seat: :east})
    |> Actions.trigger_event("after_start", %{seat: :east})

    socket
    |> assign(state: state, rules_ref: rules_ref, ruleset_json: Rules.get(rules_ref, :ruleset_json, "{}"),
      hand_length: min(17, Rules.get(rules_ref, "starting_tiles", 13)))
    |> retrieve_yaku_lists(default_fu)
  end

  def retrieve_yaku_lists(socket, default_fu) do
    rules_ref = socket.assigns.rules_ref
    score_rules = Rules.get(rules_ref, "score_calculation", %{})
    point_names = %{
      "yaku_lists" => Map.get(score_rules, "point_name", ""),
      "extra_yaku_lists" => Map.get(score_rules, "point_name", ""),
    }
    prev_selections = socket.assigns.yaku
    |> Enum.filter(& &1.selected == true)
    |> MapSet.new(& &1.name)
    parse_yaku = fn list_name ->
      Rules.get(rules_ref, list_name, [])
      |> Enum.map(fn yaku = %{"display_name" => name, "value" => value} -> %{
        name: name,
        desc: Map.get(yaku, "desc", ""),
        value: if is_list(value) do Enum.at(value, 0) else value end,
        list_name: list_name,
        value_name: Map.get(point_names, list_name, if is_list(value) do Enum.at(value, 1) else "" end),
        selected: MapSet.member?(prev_selections, name),
        index: 0,
      } end)
    end
    yaku_lists = Map.get(score_rules, "yaku_lists", [])
    extra_yaku_lists = Map.get(score_rules, "extra_yaku_lists", [])
    yaku_list_names = yaku_lists ++ extra_yaku_lists

    socket = socket
    |> assign(:yaku_list_names, yaku_list_names)
    |> assign(:yaku, 
      Enum.flat_map(yaku_list_names, parse_yaku)
      |> Enum.uniq()
      |> Enum.with_index()
      |> Enum.map(fn {yaku, i} -> %{yaku | index: i} end)
    ) 
    |> assign(:minipoint_name, Map.get(score_rules, "minipoint_name", default_fu))
    socket
  end

  defp mock_winning_tile(state, seat, win_source, winning_tile) do
    seat2 = Utils.get_seat(seat, :toimen)
    seat2 = if seat2 in state.available_seats do seat2 else Utils.get_next_player_turn(seat, state.available_seats) end
    state = if win_source == :discard do
      state
      |> GameState.update_player(seat2, &%{ &1 | pond: [winning_tile], discards: [winning_tile] })
      |> Actions.register_discard(seat2, winning_tile, true, true)
    else
      state
      |> Actions.register_discard(seat2, :"1m", true, true) # invalidate tenhou
      |> GameState.update_player(seat, &%{ &1 | draw: [winning_tile] })
    end
    state
  end

  def score_hand(state, seat, hand, calls, is_ron?, selected_yaku \\ [], minipoints \\ 0)
  def score_hand(state, _seat, [], [], _is_ron?, _selected_yaku, _minipoints), do: state
  def score_hand(state, seat, hand, calls, is_ron?, selected_yaku, minipoints) do
    wall = Enum.map(Rules.get(state.rules_ref, "wall", []), &Utils.to_tile(&1))
    dead_wall_length = Rules.get(state.rules_ref, "initial_dead_wall_length", 0)
    {wall, dead_wall} = if dead_wall_length > 0 do
      Enum.split(wall, -dead_wall_length)
    else {wall, []} end
    state = %{ state |
      wall: wall,
      dead_wall: dead_wall,
      log_state: %{log: []},
      timer: -1,
      round_result: nil,
      winners: %{},
      winner_seats: [],
      winner_index: 0,
      delta_scores: %{},
      delta_scores_reason: nil,
      next_dealer: nil,
      tags: %{},
      txns: [],
    }
    initial_score = Rules.get(state.rules_ref, "initial_score", 0)
    tile_freqs = Enum.frequencies(state.wall ++ state.dead_wall)
    all_attrs = Rules.get(state.rules_ref, :all_attrs, [])
    state = GameState.update_all_players(state, fn seat, player -> %Player{
      nickname: Atom.to_string(seat) |> String.capitalize(),
      score: initial_score,
      start_score: initial_score,
      tile_behavior: %{ player.tile_behavior | tile_freqs: tile_freqs, attrs: all_attrs }
    } end)
    {winning_tile, hand} = List.pop_at(hand, -1)
    state = GameState.update_player(state, seat, &%{ &1 | hand: hand, calls: calls })
    win_source = if is_ron? do :discard else :draw end
    state = mock_winning_tile(state, seat, win_source, winning_tile)
    # avoid haitei/houtei/early win
    state = put_in(state.wall_index, div(length(state.wall) + length(state.available_seats) * 13, 2))
    scoring_key = case Rules.get(state.rules_ref, "scoring_logic", %{}) do
      %{"ron" => _} -> if is_ron? do "ron" else "tsumo" end
      %{"win" => _} -> "win"
      _ -> nil
    end
    # add manually selected fu
    state = if minipoints > 0 do update_in(state.players[seat].counters, &Map.put(&1, "fu", minipoints)) else state end
    # score using this fu
    state = Kyoku.win(state, seat, win_source, scoring_key)
    state = Map.put(state, :timer, -1)
    # add manually selected yaku
    state = update_in(state.winners[seat].yaku, & &1 ++ selected_yaku)
    # calculate delta_scores
    winner = state.winners[seat]
    state = Actions.trigger_event(state, "after_win", winner)
    {state, delta_scores, delta_scores_reason} = Scoring.adjudicate_win_scoring(state)
    state
    |> Map.put(:delta_scores, delta_scores)
    |> Map.put(:delta_scores_reason, delta_scores_reason)
    |> Map.put(:visible_screen, :winner)
  end

  defp make_hand_flowerless(state, seat) do
    state = put_in(state.turn, seat)
    state = Buttons.recalculate_buttons(state)
    player = state.players[seat]
    # IO.inspect(Utils.sort_tiles(player.hand), label: "hand")
    # IO.inspect(player.buttons, label: "buttons")
    if not Enum.empty?(player.buttons) do
      button = cond do
        "start_flower" in player.buttons -> "start_flower"
        "start_no_flower" in player.buttons -> "start_no_flower"
        "flower" in player.buttons -> "flower"
        "nukidora" in player.buttons -> "nukidora"
        "skip" in player.buttons -> "skip"
        true -> Enum.random(player.buttons)
      end
      state = Buttons.press_button(state, seat, button)
      state = case Map.get(state.players[seat].button_choices, button, nil) do
        {:call, call_choices} ->
          {called_tile, choices} = Enum.at(call_choices, 0)
          call_choice = Enum.at(choices, 0)
          Buttons.press_call_button(state, seat, call_choice, called_tile)
        _ -> state
      end
      # RiichiAdvanced.LogControlState.print_game_state(%{game_state: state})
      if button != "skip" do
        make_hand_flowerless(state, seat)
      else state end
    else state end
  end
  defp obtain_nonflower_tile(state, seat, eligible_tiles) do
    # find a tile that exists in the wall and is not a flower
    wall = Enum.drop(state.wall, state.wall_index)
    Enum.reduce_while(Enum.shuffle(eligible_tiles), {state, nil}, fn tile, {state, _} ->
      case Enum.find_index(wall, &Utils.same_tile(tile, &1, state.players[seat].tile_behavior)) do
        nil -> {:cont, {state, nil}}
        tile_ix ->
          # swap-replace
          state = update_in(state.wall, &List.replace_at(&1, state.wall_index + tile_ix, Enum.at(state.wall, 0)))
          state = update_in(state.wall, &List.replace_at(&1, state.wall_index, tile))
          state = GameState.update_player(state, seat, &%{ &1 | hand: Utils.remove_attr(&1.draw, "_draw") ++ &1.hand, draw: [] })
          state = Actions.draw_tile(state, seat, 1)
          num_calls = length(state.players[seat].calls)
          state = make_hand_flowerless(state, seat)
          if num_calls != length(state.players[seat].calls) do
            state = put_in(state.players[seat].draw, [])
            {:cont, {state, nil}}
          else {:halt, {state, tile}} end
      end
    end)
  end

  def _generate_new_hand_v2(state, hand_length, seat, win_source) do
    # generate a 13-tile hand + a draw
    # then repeatedly:
    # - replace all flowers
    # - delete a tile
    # - calculate waits
    # - if tenpai:
    #   + draw the first wait that gives enough han
    # - otherwise:
    #   + draw a random wait (using draw action do avoid just_discarded)

    shanten_definitions = Rules.get(state.rules_ref, :shanten_definitions, %{})
    defns = [
      Map.get(shanten_definitions, :win),
      Map.get(shanten_definitions, :tenpai),
      Map.get(shanten_definitions, :iishanten),
      Map.get(shanten_definitions, :ryanshanten),
      Map.get(shanten_definitions, :sanshanten),
      Map.get(shanten_definitions, :suushanten),
      Map.get(shanten_definitions, :uushanten),
      Map.get(shanten_definitions, :roushanten),
    ] |> Enum.reject(&is_nil/1)
    min_han = Rules.get(state.rules_ref, "constants", %{}) |> Map.get("min_points", 0)
    state = update_in(state.wall, &Enum.shuffle/1)
    state = put_in(state.players[seat].hand, Enum.take(state.wall, hand_length))
    state = put_in(state.players[seat].draw, [Enum.at(state.wall, hand_length)])
    state = put_in(state.wall_index, hand_length + 1)
    state = make_hand_flowerless(state, seat)
    tile_behavior = state.players[seat].tile_behavior
    ai_state = %{
      initialized: true,
      ruleset: state.ruleset,
      tsumogiri_bot: false,
      player: state.players[seat],
      shanten_definitions: shanten_definitions,
      shanten: -1,
    }

    {state, _ai_state} = Enum.reduce_while(1..hand_length, {state, ai_state}, fn _, {state, ai_state} ->
      hand = state.players[seat].hand
      draw = state.players[seat].draw
      # IO.inspect(Utils.sort_tiles(hand), label: "hand (#{length(hand)}/#{hand_length})")
      # IO.inspect(Utils.sort_tiles(draw), label: "draw (#{length(draw)})")
      # discard a tile
      playables = Enum.with_index(hand ++ draw) # assume every tile is discardable
      ai_state = put_in(ai_state.player, state.players[seat])
      {{_discard, index}, shanten} = cond do
        state.ruleset == "american" ->
          closest_american_hands = American.calculate_closest_american_hands(state, seat, 1)
          case AIPlayer.choose_american_discard(ai_state, playables, closest_american_hands) do
            {nil, _} -> {{nil, nil}, :infinity}
            t -> t
          end
        true ->
          case AIPlayer.choose_discard(ai_state, playables, []) do
            {nil, _} -> {{nil, nil}, :infinity}
            t -> t
          end
      end
      state = cond do
        index == nil -> nil
        index < hand_length -> update_in(state.players[seat].hand, &List.delete_at(&1, index))
        index == hand_length -> update_in(state.players[seat].draw, &List.delete_at(&1, 0))
        true -> nil
      end
      cond do
        state == nil ->
          # Logger.error("Failed to discard from hand #{inspect(state.players[seat].hand)}")
          {:halt, {nil, nil}}
        state.ruleset != "american" and ai_state.shanten != -1 and ai_state.shanten - 1 != shanten ->
          # Logger.error("Could not discard #{index} from hand #{inspect(state.players[seat].hand)}: failed to advance shanten (#{ai_state.shanten}->#{shanten}), aborting")
          {:halt, {nil, nil}}
        true ->
          state = GameState.update_player(state, seat, &%{ &1 | hand: Utils.remove_attr(&1.draw, "_draw") ++ &1.hand, draw: [] })
          ai_state = put_in(ai_state.shanten, shanten)
          # calculate new waits based on shanten
          hand = state.players[seat].hand
          waits = if state.ruleset == "american" do
            case American.calculate_closest_american_hands(state, seat, 1) do
              [] -> [:"1j"]
              [am_hand | _] ->
                waits = am_hand.missing_tiles
                if :"1f" in waits do
                  [:"2f", :"3f", :"4f", :"1g", :"2g", :"3g", :"4g" | waits]
                else waits end
            end
          else
            defn = Enum.at(defns, shanten, Enum.at(defns, 0, []))
            Match.get_waits(hand, [], defn, tile_behavior)
          end
          case waits do
            [] ->
              # Logger.error("No waits for hand #{inspect(state.players[seat].hand)}, aborting")
              {:halt, {nil, nil}}
            waits when shanten > 0 ->
              # add any nonflower wait to our hand
              # IO.inspect(Utils.sort_tiles(waits), label: "waits")
              {state, wait} = obtain_nonflower_tile(state, seat, waits)
              if wait == nil do
                # Logger.error("Failed to find a tile from #{inspect(waits)} to add to hand #{inspect(state.players[seat].hand)}, aborting")
                {:halt, {nil, nil}}
              else {:cont, {state, ai_state}} end
            waits ->
              # IO.inspect(Utils.sort_tiles(hand), label: "final hand")
              # IO.inspect(Utils.sort_tiles(waits), label: "final waits")
              # add the first wait to our hand that scores well
              state = Enum.reduce_while(Enum.shuffle(waits), state, fn winning_tile, state ->
                {state, winning_tile} = obtain_nonflower_tile(state, seat, [winning_tile])
                # IO.inspect(Utils.sort_tiles(waits), label: "winning_tile")
                if winning_tile != nil do
                  scoring_logic = Rules.get(state.rules_ref, "scoring_logic", %{})
                  scoring_key = Enum.find([if win_source == :draw do "tsumo" else "ron" end, "win"], &Map.has_key?(scoring_logic, &1))
                  win_state = state
                  |> mock_winning_tile(seat, win_source, winning_tile)
                  |> Kyoku.win(seat, win_source, scoring_key)
                  winner = win_state.winners[seat]
                  # IO.inspect(Utils.sort_tiles(hand), label: "winning hand")
                  # IO.inspect(winner.points, limit: :infinity)
                  enough? = winner.points >= min_han or winner.points2 > 0
                  if enough? do {:halt, win_state} else {:cont, state} end
                else {:cont, state} end
              end)
              {:halt, if Enum.empty?(state.winner_seats) do
                Logger.error("Failed to find a final wait from #{inspect(waits)} to add to tenpai hand #{inspect(state.players[seat].hand)}, aborting")
                {nil, nil}
              else {state, ai_state} end}
          end
      end
    end)
    state
  end

  @removed_statuses MapSet.new(["initial_flowers", "match_start", "first_charleston", "charleston_right", "charleston_across", "charleston_left"])
  def generate_new_hand_v2(state, hand_length) do
    if Rules.get(state.rules_ref, :shanten_definitions) == nil do
      # IO.puts("can't generate hands due to no shanten definitions")
      %{}
    else
      seat = Enum.random(state.available_seats)
      win_source = Enum.random([:discard, :draw])

      # prepare state
      state = GameState.initialize_new_round(state)
      state = for seat2 <- state.available_seats, reduce: state do
        state -> GameState.update_player(state, seat2, &%{ &1 | hand: [], draw: [], status: MapSet.difference(&1.status, @removed_statuses) })
      end
      state = Actions.change_turn(state, seat)
      state = put_in(state.players[seat].draw, [])

      case _generate_new_hand_v2(state, hand_length, seat, win_source) do
        nil ->
          # IO.puts("failed to generate hand")
          %{}
        state -> 
          state = Map.put(state, :win_source, win_source)
          state = Map.put(state, :timer, -1)
          state = Map.put(state, :visible_screen, nil)
          winning_tile = state.winners[seat].winning_tile
          if winning_tile == nil do
            # Logger.error("Somehow failed to get a winning tile for hand #{inspect(state.players[seat].hand)}, win source is #{inspect(win_source)}, seat is #{inspect(seat)}, winner seats is #{inspect(state.winner_seats)}")
            RiichiAdvanced.LogControlState.print_game_state(%{game_state: state})
            %{}
          else
            # IO.puts("successfully generated hand")
            %{
              state: state,
              rules_ref: state.rules_ref,
              hand: Utils.sort_tiles(state.players[seat].hand) ++ [winning_tile],
              calls: state.players[seat].calls,
              win_source: win_source,
              seat: seat,
            }
          end
      end
    end
  end

  defp load_pregenerated_hand(socket) when not socket.assigns.generating, do: socket
  defp load_pregenerated_hand(socket) do
    case socket.assigns.generated_hands do
      [] -> socket
      [result | generated_hands] ->
        socket = assign(socket, :generated_hands, generated_hands)
        socket = assign(socket, result)
        socket = assign(socket, :generating, false)
        socket = assign(socket, :visible_screen, nil)
        hand = Utils.strip_attrs(result.hand, :invisible)
        calls = Enum.map(result.calls, fn {name, call} -> {name, Utils.strip_attrs(call, :invisible)} end)
        assign(socket, :hand_str, Utils.serialize_hand(Enum.drop(hand, -1), calls, Enum.take(hand, -1)))
    end
  end

  # how many hand tiles should a length n call represent?
  def call_repr_size(1), do: 0
  def call_repr_size(2), do: 2
  def call_repr_size(_), do: 3

  def handle_event("back", _assigns, socket) do
    socket = push_navigate(socket, to: ~p"/?nickname=#{socket.assigns.nickname}&lang=#{socket.assigns.lang}&ruleset=#{socket.assigns.ruleset}")
    {:noreply, socket}
  end

  def handle_event("double_clicked", _assigns, socket), do: {:noreply, socket}
  def handle_event("right_clicked", _assigns, socket), do: {:noreply, socket}
  def handle_event("switch_ruleset", %{"ruleset" => ruleset}, socket), do: {:noreply, push_patch(socket, to: ~p"/scoringtest?ruleset=#{ruleset}")}
  def handle_event("save_config", %{"value" => value}, socket), do: {:noreply, socket |> assign(:config, value) |> assign(:room_state, RoomState.start_update_rules_task(socket.assigns.room_state))}

  def handle_event("toggle_mod", %{"mod" => mod, "enabled" => enabled}, socket) do
    update_mods(socket, RoomState.toggle_mod(socket.assigns.room_state, mod, enabled != "true"))
  end

  def handle_event("change_mod_config", %{"mod" => mod, "name" => name} = params, socket) do
    update_mods(socket, RoomState.change_mod_config(socket.assigns.room_state, mod, name, String.to_integer(params[name])))
  end

  def handle_event("toggle_category", %{"category" => category}, socket) do
    update_mods(socket, RoomState.toggle_category(socket.assigns.room_state, category))
  end

  def handle_event("reset_mods_to_default", _params, socket) do
    update_mods(socket, RoomState.reset_mods_to_default(socket.assigns.room_state))
  end

  def handle_event("randomize_mods", _params, socket) do
    update_mods(socket, RoomState.randomize_mods(socket.assigns.room_state))
  end

  def handle_event("import_mods", %{"mods" => json}, socket) do
    case RoomState.decode_mods(json) do
      nil -> {:reply, %{ok: false}, socket}
      mods ->
        room = RoomState.import_mods(socket.assigns.room_state, mods)
        {:reply, %{ok: true}, assign(socket, :room_state, RoomState.start_update_rules_task(room))}
    end
  end

  def handle_event("export_mods", params, socket) do
    mods = RoomState.get_enabled_mods(socket.assigns.room_state)
    if params["local"] do
      {:reply, %{mods: mods}, socket}
    else
      {:noreply, push_event(socket, "export-mods", %{mods: Jason.encode!(mods)})}
    end
  end

  # for hand selection component
  def handle_event("add_hand_tile", %{"tile" => serialized_tile}, socket) do
    [tile | attrs] = String.split(serialized_tile, "#")
    tile = Utils.construct_tile(tile, attrs)
    hand = Enum.take(socket.assigns.hand ++ [tile], 1 + socket.assigns.hand_length)
    hand_str = if length(hand) > socket.assigns.hand_length do
      Utils.serialize_hand(Enum.drop(hand, -1), socket.assigns.calls, Enum.take(hand, -1))
    else Utils.serialize_hand(hand, socket.assigns.calls) end
    socket = socket
    |> assign(:hand, hand)
    |> assign(:hand_str, hand_str)
    {:noreply, socket}
  end
  def handle_event("remove_hand_tile", %{"index" => index}, socket) do
    {ix, _} = Integer.parse(index)
    hand = List.delete_at(socket.assigns.hand, ix)
    hand_str = Utils.serialize_hand(hand, socket.assigns.calls)
    socket = socket
    |> assign(:hand, hand)
    |> assign(:hand_str, hand_str)
    {:noreply, socket}
  end
  def handle_event("include_hand_tile", %{"index" => index}, socket) when socket.assigns.selected_call_button != nil do
    {ix, _} = Integer.parse(index)
    new_selections = [ix | socket.assigns.call_selection_ixs]
    button = socket.assigns.call_buttons[socket.assigns.selected_call_button]
    call_length = 1 + length(Map.get(button, "call", [nil, nil, nil]) |> Enum.at(0))
    if length(new_selections) == call_length do
      call_tiles = Enum.map(new_selections, &Enum.at(socket.assigns.hand, &1))
      [called_tile | call_choice] = Enum.map(call_tiles, &Utils.to_tile/1)
      style = Map.get(button, "call_style", %{})
      style = Map.get(style, "kamicha", Map.get(style, "self", nil))
      new_call_tiles = if style != nil do Utils.style_call(style, call_choice, called_tile) else [called_tile | call_choice] end
      new_call_tiles = if Enum.all?(new_call_tiles, &Utils.has_attr?(&1, "facedown")) do
        [called_tile | call_choice]
      else new_call_tiles end
      new_call = {socket.assigns.selected_call_button, new_call_tiles}
      hand_length = socket.assigns.hand_length - call_repr_size(call_length)
      hand = socket.assigns.hand -- call_tiles
      calls = [new_call | socket.assigns.calls]
      hand_str = if length(hand) > hand_length do
        Utils.serialize_hand(Enum.drop(hand, -1), calls, Enum.take(hand, -1))
      else Utils.serialize_hand(hand, calls) end
      socket = socket
      |> assign(:hand, hand)
      |> assign(:calls, calls)
      |> assign(:hand_str, hand_str)
      |> assign(:selected_call_button, nil)
      |> assign(:call_selection_ixs, [])
      |> assign(:hand_length, hand_length)
      {:noreply, socket}
    else
      socket = assign(socket, :call_selection_ixs, new_selections)
      {:noreply, socket}
    end
  end
  def handle_event("include_hand_tile", _assigns, socket), do: {:noreply, socket}
  def handle_event("exclude_hand_tile", %{"index" => index}, socket) do
    {ix, _} = Integer.parse(index)
    socket = assign(socket, :call_selection_ixs, List.delete(socket.assigns.call_selection_ixs, ix))
    {:noreply, socket}
  end
  def handle_event("select_call_button", %{"name" => name}, socket) do
    socket = assign(socket, :selected_call_button, name)
    {:noreply, socket}
  end
  def handle_event("deselect_call_button", _assigns, socket) do
    socket = assign(socket, :selected_call_button, nil)
    socket = assign(socket, :call_selection_ixs, [])
    {:noreply, socket}
  end
  def handle_event("remove_call", %{"index" => index}, socket) do
    {ix, _} = Integer.parse(index)
    {_name, call} = Enum.at(socket.assigns.calls, ix, {nil, []})
    call = Utils.remove_attr(call, ["_sideways", "_facedown"])
    call_size = call_repr_size(length(call))
    call = Enum.take(call, call_size)
    
    hand_length = socket.assigns.hand_length
    {hand, winning_tiles} = Enum.split(socket.assigns.hand, hand_length)
    hand = hand ++ call ++ Enum.take(winning_tiles, 1)
    calls = List.delete_at(socket.assigns.calls, ix)

    hand_length = socket.assigns.hand_length + call_size
    hand_str = if length(hand) > hand_length do
      Utils.serialize_hand(Enum.take(hand, hand_length), calls, Enum.at(hand, hand_length))
    else Utils.serialize_hand(hand, calls) end
    socket = socket
    |> assign(:hand_length, hand_length)
    |> assign(:hand, hand)
    |> assign(:calls, calls)
    |> assign(:hand_str, hand_str)
    {:noreply, socket}
  end

  # for yaku_selection_component
  @dirs ["east", "south", "west", "north"]
  def handle_event("options_changed", %{"round" => round, "seat" => seat, "pot" => pot, "honba" => honba}, socket) do
    available_seats = socket.assigns.state.available_seats
    round_num = Enum.find_index(@dirs, & &1 == round)
    seat_num = Enum.find_index(@dirs, & &1 == seat)
    kyoku = if is_integer(round_num) do
      round_num * length(available_seats)
    else socket.assigns.state.kyoku end
    seat = if is_integer(seat_num) do
      String.to_existing_atom(seat)
    else socket.assigns.seat end
    pot = case Integer.parse(pot) do
      {pot, _rest} -> pot
      :error -> socket.assigns.state.pot
    end
    honba = case Integer.parse(honba) do
      {honba, _rest} -> honba
      :error -> socket.assigns.state.honba
    end
    result = %{kyoku: kyoku, pot: pot, honba: honba}
    socket = assign(socket, :state, Map.merge(socket.assigns.state, result))
    socket = assign(socket, :seat, seat)
    {:noreply, socket}
  end
  def handle_event("toggle_yaku", %{"index" => index, "selected" => selected}, socket) do
    selected = selected == "true"
    case Integer.parse(index) do
      {ix, _rest} -> 
        socket = assign(socket, :yaku, List.update_at(socket.assigns.yaku, ix, &Map.put(&1, :selected, not selected)))
        {:noreply, socket}
      :error -> {:noreply, socket}
    end
  end
  def handle_event("change_yaku_value", %{"index" => index, "yaku-value" => value}, socket) do
    with {ix, _rest} <- Integer.parse(index),
         {value, _rest} <- Integer.parse(value) do {ix, value} end
    |> case do
      {ix, value} ->
        socket = assign(socket, :yaku, List.update_at(socket.assigns.yaku, ix, &Map.put(&1, :value, value)))
        {:noreply, socket}
      :error -> {:noreply, socket}
    end
  end
  def handle_event("clear_yaku", _assigns, socket) do
    yaku = socket.assigns.yaku
    socket = assign(socket, :yaku, Enum.map(yaku, &Map.put(&1, :selected, false)))
    {:noreply, socket}
  end
  def handle_event("change_minipoints_value", %{"value" => minipoints}, socket) do
    case Integer.parse(minipoints) do
      {minipoints, _rest} -> {:noreply, assign(socket, :minipoints, minipoints)}
      :error -> {:noreply, socket}
    end
  end

  def handle_event("ready_for_next_round", _assigns, socket) do
    socket = if socket.assigns.state.visible_screen == :winner do
      assign(socket, :state, %{socket.assigns.state | visible_screen: :scores})
    else
      assign(socket, :state, %{socket.assigns.state | visible_screen: nil})
    end
    {:noreply, socket}
  end

  def handle_event("submit_hand", assigns, socket) do
    # load the hand from hand_str if it differs
    hand_str = Map.get(assigns, "hand_str")
    socket = if hand_str != socket.assigns.hand_str do
      {hand, calls, winning_tile} = Utils.deserialize_hand(hand_str, socket.assigns.rules_ref)
      hand_length = min(17, Rules.get(socket.assigns.rules_ref, "starting_tiles", 13))
      hand_length = hand_length - Enum.sum(Enum.map(calls, &call_repr_size(length(elem(&1, 1)))))
      hand = Enum.take(hand, hand_length) ++ if winning_tile != nil do [winning_tile] else [] end
      socket
      |> assign(:hand, hand)
      |> assign(:calls, calls)
      |> assign(:selected_call_button, nil)
      |> assign(:call_selection_ixs, [])
      |> assign(:hand_length, hand_length)
      |> assign(:hand_str, hand_str)
    else socket end
    cond do
      Map.has_key?(assigns, "clear") ->
        socket = assign(socket, :hand_str, "")
        socket = assign(socket, :hand, [])
        socket = assign(socket, :calls, [])
        {:noreply, socket}
      Map.has_key?(assigns, "generate") ->
        state = socket.assigns.state
        hand_length = socket.assigns.hand_length
        socket = assign(socket, :generating, true)
        socket = if socket.assigns.generated_hands == [] do
          socket = for job <- @generation_jobs, reduce: socket do
            socket -> start_async(socket, job, fn -> generate_new_hand_v2(state, hand_length) end)
          end
          start_async(socket, :load_generated_hand_abort, fn -> Process.sleep(5000) end)
        else
          load_pregenerated_hand(socket)
        end
        {:noreply, socket}
      Map.has_key?(assigns, "ron") or Map.has_key?(assigns, "tsumo") ->
        # silent 4MB limit
        if byte_size(socket.assigns.config) <= 4 * 1024 * 1024 do
          state = socket.assigns.state
          seat = if socket.assigns.seat not in state.available_seats do :east else socket.assigns.seat end
          state = state
          |> Map.put(:ruleset, socket.assigns.ruleset)
          |> Map.put(:players, Map.new(state.available_seats, fn seat -> {seat, %Player{}} end))
          |> Map.put(:marking, Map.new(state.available_seats, fn seat -> {seat, []} end))
          |> Map.put(:config, socket.assigns.config)
          |> Map.put(:room_code, "scoringtest_" <> String.slice(socket.assigns.session_id, 0..7))
          |> Map.put(:rules_ref, socket.assigns.rules_ref)
          |> Map.put(:messages_states, Map.new([{seat, [{socket.assigns.session_id, socket.assigns.messages_state}]}]))
          |> GameState.initialize_new_round()
          is_ron? = Map.has_key?(assigns, "ron")    
          hand = Enum.map(socket.assigns.hand, &Utils.to_tile(&1))
          calls = socket.assigns.calls
          selected_yaku = get_selected_yaku(socket.assigns.yaku)
          minipoints = socket.assigns.minipoints
          socket = socket
          |> start_async(:put_state, fn -> score_hand(state, seat, hand, calls, is_ron?, selected_yaku, minipoints) end)
          |> assign(:loading, true)
          {:noreply, socket}
        else
          {:noreply, socket}
        end
      true ->
        {:noreply, socket}
    end
  end

  def handle_event(_event, _assigns, socket) do
    {:noreply, socket}
  end

  defp update_mods(socket, room) do
    {:noreply, assign(socket, :room_state, RoomState.start_update_rules_task(room))}
  end

  def handle_async({:load_generated_hand, _job}, {:ok, %{hand: [_ | _], rules_ref: rules_ref} = result}, socket)
      when rules_ref == socket.assigns.rules_ref do
    hands = [result | socket.assigns.generated_hands]
    {:noreply, socket |> assign(:generated_hands, hands) |> load_pregenerated_hand()}
  end
  def handle_async(:load_generated_hand_abort, {:ok, _}, socket), do: {:noreply, socket |> assign(:generating, false)}

  def handle_async(:put_state, {:ok, state}, socket) do
    socket = socket
    |> assign(:state, state)
    |> assign(:loading, false)
    {:noreply, socket}
  end

  def handle_async(_id, _result, socket), do: {:noreply, socket}

  def handle_info({:"ETS-TRANSFER", rules_ref, pid, _}, %{assigns: %{room_state: %{rules_pid: %Task{pid: pid}}}} = socket) do
    ruleset = Rules.get(rules_ref, :ruleset)
    socket = if ruleset != socket.assigns.ruleset do
      socket
      |> load_default_mods(ruleset, rules_ref)
      |> assign(calls: [], call_selection_ixs: [], call_buttons: %{}, selected_call_button: nil)
    else
      socket = Enum.reduce([:put_state, :load_generated_hand_abort | @generation_jobs], socket, &cancel_async(&2, &1))
      socket = load_scoring_rules(socket, rules_ref, nil)
      rules_ref = socket.assigns.rules_ref
      socket = assign(socket, generated_hands: [], generating: false, loading: false,
        hand: Enum.take(socket.assigns.hand, socket.assigns.hand_length + 1))

      wall = Rules.get(rules_ref, "wall", [])
      socket = assign(socket, :tiles, Utils.sort_tiles(Enum.uniq(Enum.map(wall, &Utils.to_tile/1))))
      call_buttons = Rules.get(rules_ref, "buttons", [])
      |> Enum.filter(fn {_name, button} -> Map.has_key?(button, "call") end)
      call_button_display_names = call_buttons
      |> Enum.map(fn {_name, button} -> Map.get(button, "display_name", "") end)
      |> Enum.frequencies()
      call_buttons = call_buttons
      |> Map.new(fn {name, button} ->
        display_name = Map.get(button, "display_name", "")
        if call_button_display_names[display_name] > 1 do
          {name, Map.put(button, "disambiguate", name)}
        else {name, button} end
      end)
      assign(socket, :call_buttons, call_buttons)
    end
    {:noreply, socket}
  end

  def handle_info({:"ETS-TRANSFER", rules_ref, _pid, _extra}, socket) do
    :ets.delete(rules_ref)
    {:noreply, socket}
  end

  def handle_info(%{topic: topic, event: "messages_updated", payload: %{"state" => state}}, socket) do
    if topic == "messages:" <> socket.assigns.session_id do
      socket = assign(socket, :messages, state.messages)
      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:reindex_hand, from, to}, socket) do
    hand = socket.assigns.hand
    n = length(hand)
    if n >= 1 do
      # force_rerender? = from >= n # TODO not sure how to fix moving from winning tile to other side of call
      from = min(from, n-1)
      to = min(to, n-1)
      {l1, [tile | r1]} = Enum.split(hand, from)
      {l2, r2} = Enum.split(l1 ++ r1, to)
      new_hand = l2 ++ [tile] ++ r2
      socket = assign(socket, :hand, new_hand)
      {:noreply, socket}
    else {:noreply, socket} end
  end

  def handle_info(_info, socket), do: {:noreply, socket}

  def handle_params(params, _uri, socket) do
    ruleset = Map.get(params, "ruleset", "riichi")
    socket = if connected?(socket) and (socket.assigns.rules_ref == nil or ruleset != socket.assigns.room_state.ruleset) do
      switch_to_ruleset(socket, ruleset)
    else socket end
    {:noreply, socket}
  end

  # since we call `after_start` and that might call actions like `draw`
  # which calls `GenServer.cast` with a message like `:calculate_playable_indices`
  # we need this to handle the message (i.e. not crash)
  def handle_cast(_msg, state), do: {:noreply, state}

end
