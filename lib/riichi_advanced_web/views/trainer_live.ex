defmodule RiichiAdvancedWeb.TrainerLive do
  alias RiichiAdvanced.AIPlayer
  alias RiichiAdvanced.Constants
  alias RiichiAdvanced.GameState
  alias RiichiAdvanced.GameState.Actions
  alias RiichiAdvanced.GameState.American
  alias RiichiAdvanced.GameState.Buttons
  alias RiichiAdvanced.GameState.Conditions
  alias RiichiAdvanced.GameState.Game
  alias RiichiAdvanced.GameState.Kyoku
  alias RiichiAdvanced.GameState.Player
  alias RiichiAdvanced.GameState.Rules
  alias RiichiAdvanced.GameState.Scoring
  alias RiichiAdvanced.Match
  alias RiichiAdvanced.ModLoader
  alias RiichiAdvanced.Riichi
  alias RiichiAdvanced.RoomState
  alias RiichiAdvanced.Utils
  alias RiichiAdvancedWeb.LanPreferences
  use RiichiAdvancedWeb, :live_view
  import RiichiAdvancedWeb.Translations
  require Logger

  def mount(params, session, socket) do
    params = LanPreferences.with_defaults(params, socket)
    socket = socket
    |> assign(:session_id, session["session_id"])
    |> assign(:messages, [])
    |> assign(:messages_state, nil)
    |> assign(:nickname, Map.get(params, "nickname", ""))
    |> assign(:lang, Map.get(params, "lang", "en"))
    |> assign(:initial_ruleset, Map.get(params, "ruleset", "riichi"))
    |> assign(:config, ModLoader.default_config())
    |> assign(:generating, false)
    |> assign(:rules_loading, true)
    |> assign(:question_error, false)
    |> assign(:correct, nil)
    |> assign(:seat, :east)
    |> assign(:state, %Game{
      ruleset: "riichi",
      room_code: "",
      winners: %{},
      winner_seats: [],
      winner_index: 0,
      timer: -1,
      visible_screen: nil,
      players: Map.new([:east, :south, :west, :north], fn seat -> {seat, %Player{}} end),
      delta_scores: %{},
      delta_scores_reason: nil,
      available_seats: [:east, :south, :west, :north],
      txns: [],
      kyoku: 0,
      next_dealer: nil,
      rules_text: %{},
      rules_text_order: [],
      game_active: true,
      turn: :east,
      actions: [],
      wall: [],
      wall_index: 0,
      interruptible_actions: %{},
      marking: Map.new([:east, :south, :west, :north], fn seat -> {seat, []} end),
      mutex: nil,
      smt_solver: nil,
      log_loading_mode: true,
    })
    |> assign(:room_state, %{
      scoring_test: true,
      ruleset: "riichi",
      mods: %{},
      categories: [],
      room_code: "",
      rules_pid: nil,
    })
    |> assign(:ruleset, nil)
    |> assign(:yaku, [])
    |> assign(:yaku_list_names, [])
    |> assign(:minipoint_name, "Fu")
    |> assign(:minipoints, 0)
    |> assign(:win_source, :discard)
    |> assign(:hand, [])
    |> assign(:hand_length, 13) # excludes winning tile
    |> assign(:calls, [])
    |> assign(:display_calls, [])
    |> assign(:rules_ref, nil)
    |> assign(:ruleset_json, "{}")
    |> assign(:hand_str, "")

    if connected?(socket) do
      uuid = Ecto.UUID.generate()
      socket = assign(socket, :uuid, uuid)
      {:ok, _pid} = Mutex.start_link(name: Utils.via_registry("mutex", "trainer", uuid))
      {:ok, _pid} = ExSMT.Solver.start_link(name: Utils.via_registry("smt_solver", "trainer", uuid), room_code: uuid, ruleset: "trainer")
      [{mutex, _}] = Utils.registry_lookup("mutex", "trainer", uuid)
      [{smt_solver, _}] = Utils.registry_lookup("smt_solver", "trainer", uuid)
      socket = assign(socket, :room_state, %{ socket.assigns.room_state |
        ruleset: "riichi",
        room_code: uuid,
      })
      socket = assign(socket, :state, %{ socket.assigns.state | mutex: mutex, smt_solver: smt_solver })
      messages_init = RiichiAdvanced.MessagesState.link_player_socket(socket.root_pid, socket.assigns.session_id)
      socket = if Map.has_key?(messages_init, :messages_state) do
        socket = assign(socket, :messages_state, messages_init.messages_state)
        # subscribe to message updates
        Phoenix.PubSub.subscribe(RiichiAdvanced.PubSub, "messages:" <> socket.assigns.session_id)
        GenServer.cast(messages_init.messages_state, :poll_messages)
        socket
      else socket end
      {:ok, socket}
    else
      {:ok, socket}
    end
  end

  def render(assigns) do
    ~H"""
    <div id="container" class="trainer-view" phx-hook="ClickListener">
      <input id="tile-numbers-checkbox" type="checkbox" class="tile-numbers-checkbox" phx-update="ignore">
      <label for="tile-numbers-checkbox" class="game-bottom-element">123</label>
      <div class="trainer-container">
        <input id="show-mods" name="scoringtest-header" type="radio" phx-update="ignore">
        <input id="show-config" name="scoringtest-header" type="radio" phx-update="ignore">
        <input id="show-none" name="scoringtest-header" type="radio" phx-update="ignore">
        <header>
          <div><%= t(@lang, "Ruleset") %></div>
          <form>
            <select name="ruleset" class="ruleset-dropdown" phx-change="switch_ruleset" aria-label={t(@lang, "Ruleset")}>
              <%= for {ruleset, name, _desc} <- Constants.available_rulesets(), ruleset != "custom" do %>
                <option value={ruleset} selected={ruleset == @ruleset}><%= dt(@lang, name) %></option>
              <% end %>
            </select>
          </form>
          <label for="show-mods"><%= t(@lang, "Mods") %></label>
          <label for="show-config"><%= t(@lang, "Config") %></label>
          <label for="show-none"><%= t(@lang, "None") %></label>
        </header>
        <div class="trainer-hand-outer-container">
          <div class="trainer-question-context" :if={@hand != []}>
            <% round_wind = Riichi.get_round_wind(@state.kyoku, length(@state.available_seats)) %>
            <% seat_wind = Riichi.get_seat_wind(@state.kyoku, @seat, @state.available_seats) %>
            <span><%= t(@lang, "Round Wind") %> <%= dt(@lang, Atom.to_string(round_wind)) %></span>
            <span class="seat-display"><%= t(@lang, "Seat Wind") %> <%= dt(@lang, Atom.to_string(seat_wind)) %></span>
            <span class="win-source-display"><%= dt(@lang, @state.winners[@seat].winning_tile_text) %></span>
            <% indicators = Enum.reject(GameState.get_revealed_tiles(@state), &is_nil/1) %>
            <span class="trainer-indicators" :if={indicators != []}>
              <%= t(@lang, "Dora indicators") %>
              <div class={Utils.get_tile_class(tile, nil, %{}, ["flat"])} :for={tile <- indicators}></div>
            </span>
          </div>
          <div class="trainer-hand-container hand winning-hand">
            <%= for {tile, i} <- Enum.with_index(@hand) |> Enum.take(@hand_length) do %>
              <div class={tile |> Utils.to_tile() |> Utils.get_tile_class(-1, %{}, [])}></div>
            <% end %>
            <%= if length(@hand) < @hand_length do %>
              <%= for _i <- length(@hand)..(@hand_length - 1)//1 do %>
                <div class={"tile 1x"}></div>
              <% end %>
            <% end %>
            <%= for {{name, call}, i} <- Enum.with_index(@display_calls) do %>
              <div class={["call", (name == "_flowers" and length(call) > 3) && "winning-flowers"]}>
                <div class="flower-count" :if={name == "_flowers" and length(call) > 3}>&#215;<%= length(call) %></div>
                <div class={tile |> Utils.to_tile() |> Utils.get_tile_class(-1, %{}, [])} :for={tile <- call}></div>
              </div>
            <% end %>
            <%= if length(@hand) > @hand_length do %>
              <div class={@hand |> Enum.at(-1) |> Utils.to_tile() |> Utils.get_tile_class(-1, %{}, [])}></div>
            <% else %>
              <div class={"tile 1x"}></div>
            <% end %>
          </div>
        </div>
        <div class="yaku-outer-container">
          <.live_component module={RiichiAdvancedWeb.YakuSelectionComponent}
            id="scoringtest-yaku"
            lang={@lang}
            ruleset={@ruleset}
            yaku={@yaku}
            yaku_list_names={@yaku_list_names}
            minipoints={@minipoints}
            minipoint_name={@minipoint_name} />
        </div>
        <div class="mods-container">
          <.live_component module={RiichiAdvancedWeb.ModSelectionComponent}
            id="scoringtest-mods"
            lang={@lang}
            ruleset={@ruleset}
            mods={@room_state.mods}
            categories={@room_state.categories}
            saved_mods={true} />
        </div>
        <div class="config-container">
          <textarea name="config" phx-blur="save_config"><%= @config %></textarea>
        </div>
        <form phx-submit="submit_check" class="scoring-test-bottom-buttons">
          <input type="text" name="hand_str" value={@hand_str} readonly>
          <span class="trainer-feedback" role="status">
            <%= cond do %>
              <% @question_error -> %><%= t(@lang, "Could not generate a hand. Try again.") %>
              <% @correct == true -> %><%= t(@lang, "Correct!") %>
              <% @correct == false -> %><%= t(@lang, "Incorrect!") %>
              <% true -> %>
            <% end %>
          </span>
          <%= if @rules_loading || @generating do %>
            <button type="button" disabled><%= t(@lang, if(@generating, do: "Generating...", else: "Loading...")) %></button>
          <% else %>
            <button name="new_hand" class="shrink" type="submit"><%= t(@lang, if(@hand == [], do: "New Hand", else: "Next Hand")) %></button>
            <button name="check" type="submit" :if={@hand != [] && is_nil(@correct)}><%= t(@lang, "Check") %></button>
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
        <.live_component module={RiichiAdvancedWeb.RulesPopoverComponent} id="rules-popover" rules_text={@state.rules_text} rules_text_order={@state.rules_text_order} lang={@lang} />
      </div>
      <div class="top-right-container">
        <.live_component module={RiichiAdvancedWeb.MenuButtonsComponent} id="menu-buttons" lang={@lang} />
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
  
  defp switch_to_ruleset(socket, ruleset) do
    ruleset = if ruleset != "custom" and List.keymember?(Constants.available_rulesets(), ruleset, 0), do: ruleset, else: "riichi"
    if socket.assigns.rules_ref == nil or ruleset != socket.assigns.room_state.ruleset do
      socket
      |> assign(:room_state, %{socket.assigns.room_state | ruleset: ruleset, mods: %{}})
      |> reload_rules()
    else
      socket
    end
  end

  defp reload_rules(socket) do
    socket
    |> cancel_async(:load_generated_hand)
    |> assign(rules_loading: true, generating: false, correct: nil, question_error: false,
      hand: [], calls: [], display_calls: [], hand_str: "", minipoints: 0,
      state: %{socket.assigns.state | visible_screen: nil})
    |> assign(:room_state, RoomState.start_update_rules_task(socket.assigns.room_state))
  end

  def retrieve_yaku_lists(socket) do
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
    |> assign(:minipoint_name, Map.get(score_rules, "minipoint_name", "Fu"))
    socket
  end

  defp skip_buttons(state) do
    for _ <- 1..4, reduce: state do
      state -> for {seat, player} <- state.players, reduce: state do
        state -> cond do
          not Enum.empty?(player.buttons) ->
            button = cond do
              "start_flower" in player.buttons -> "start_flower"
              "start_no_flower" in player.buttons -> "start_no_flower"
              "flower" in player.buttons -> "flower"
              "start_joker" in player.buttons -> "start_joker"
              "joker" in player.buttons -> "joker"
              "nukidora" in player.buttons -> "nukidora"
              "skip" in player.buttons -> "skip"
              true -> Enum.random(player.buttons)
            end
            Buttons.press_button(state, seat, button)
          not Enum.empty?(player.call_buttons) ->
            called_tile = player.call_buttons
            |> Map.keys()
            |> Enum.filter(fn tile -> not Enum.empty?(player.call_buttons[tile]) end)
            |> Enum.random()
            call_choice = Enum.random(player.call_buttons[called_tile])
            Buttons.press_call_button(state, seat, call_choice, called_tile)
          true -> state
        end
      end
    end
  end

  @removed_statuses MapSet.new(["initial_flowers", "match_start", "first_charleston", "charleston_right", "charleston_across", "charleston_left"])
  def generate_new_hand(state, hand_length) do
    if definitions = Rules.get(state.rules_ref, :shanten_definitions) do
      generate_new_hand(state, hand_length, definitions)
    end
  end

  defp generate_new_hand(starting_game_state, hand_length, shanten_definitions) do
    # the strategy is basically to draw and discard 100 times
    # using the default ai logic, until we win
    # if unsuccessful, try again up to 10 times
    starting_game_state = starting_game_state
    |> Map.update!(:players, &Map.take(&1, starting_game_state.available_seats))
    |> Map.delete(:win_source)
    seat = Enum.random(starting_game_state.available_seats)
    win_source = Enum.random([:discard, :draw])
    win_button = if win_source == :draw, do: "tsumo", else: "ron"
    win_conditions = get_in(Rules.get(starting_game_state.rules_ref, "buttons", %{}), [win_button, "show_when"])
    starting_ai_state = %{
      initialized: true,
      tsumogiri_bot: false,
      player: starting_game_state.players[seat],
      shanten_definitions: shanten_definitions,
      shanten: :infinity,
    }
    min_han = Rules.get(starting_game_state.rules_ref, "constants", %{}) |> Map.get("min_points", 0)
    han = Rules.get(starting_game_state.rules_ref, "score_calculation", %{}) |> Map.get("point_name", "Han")
    {state, _ai_state} = Enum.reduce_while(1..10, nil, fn _i, _ ->
      # start a new round but clear everyone else's hand (so we can skip tenpai checks)
      state = %{GameState.initialize_new_round(starting_game_state) | interruptible_actions: %{}}
      state = for seat2 <- state.available_seats, seat2 != seat, reduce: state do
        state -> GameState.update_player(state, seat2, &%{ &1 | hand: [], draw: [] })
      end
      state = for seat2 <- state.available_seats, reduce: state do
        state -> GameState.update_player(state, seat2, &%{ &1 | status: MapSet.difference(&1.status, @removed_statuses) })
      end
      # change to our turn, which should make us draw a tile
      # if not, force drawing a tile
      state = put_in(state.players[state.turn].draw, [])
      state = Actions.change_turn(state, seat)
      state = if Enum.empty?(state.players[seat].draw) do
        Actions.draw_tile(state, seat, 1)
      else state end
      ai_state = starting_ai_state
      {state, ai_state} = Enum.reduce_while(1..100, {state, ai_state}, fn _j, {state, ai_state} ->
        # deal with buttons
        state = state |> Buttons.recalculate_buttons() |> skip_buttons()

        # recalculate playables
        player = state.players[seat]
        state = put_in(state.players[seat].cache.playable_indices, for {tile, ix} <- Enum.with_index(player.hand ++ player.draw), GameState.is_playable?(state, seat, tile, true) do ix end)

        player = state.players[seat]
        ai_state = Map.put(ai_state, :player, player)
        # check tenpai
        tenpai = ai_state.shanten == 0 or Match.match_hand(player.hand, [], shanten_definitions.tenpai, player.tile_behavior)
        candidate = if tenpai do
          # grab the first wait we find that scores enough points
          waits = Match.get_waits(player.hand, [], shanten_definitions.win, player.tile_behavior)
          Enum.find_value(Enum.drop(state.wall, state.wall_index), fn tile ->
            if Utils.has_matching_tile?(waits, [tile]) do
              candidate = prepare_win(state, seat, tile, win_source)
              allowed? = if win_conditions do
                Conditions.check_cnf_condition(candidate, win_conditions, %{seat: seat, call_name: win_button})
              else
                Scoring.seat_scores_points(candidate, han, min_han, 0, seat, [tile], win_source)
              end
              if allowed?, do: {tile, candidate}
            end
          end)
        else nil end
        if candidate != nil do
          {wait, state} = candidate
          scoring_logic = Rules.get(state.rules_ref, "scoring_logic")
          scoring_key = Enum.find([win_button, "win"], &Map.has_key?(scoring_logic, &1))
          state = Kyoku.win(state, seat, win_source, scoring_key)
          state = GameState.update_player(state, seat, &%{ &1 | draw: [wait] })
          state = Map.put(state, :win_source, win_source)
          state = Map.put(state, :timer, -1)
          state = Map.put(state, :visible_screen, nil)
          {:halt, {state, ai_state}}
        else
          params = %{
            seat: seat,
            player: player,
            open_riichis: GameState.get_open_riichi_hands(state),
            visible_tiles: GameState.get_visible_tiles(state, seat),
          }
          playables = AIPlayer.get_playables(ai_state, params, fn tile -> GameState.is_playable?(state, seat, tile, true) end)
          {{discard, index}, shanten} = cond do
            Enum.empty?(playables) ->
              Logger.error("No playables as #{seat}!")
              {{nil, 0}, :infinity}
            state.ruleset == "american" ->
              closest_american_hands = American.calculate_closest_american_hands(state, seat, 5)
              case AIPlayer.choose_american_discard(ai_state, playables, closest_american_hands) do
                {nil, _} -> {Enum.at(playables, -1), :infinity} # tsumogiri, or last playable tile
                t -> t
              end
            true ->
              case AIPlayer.choose_discard(ai_state, playables, params.visible_tiles) do
                {nil, _} -> {Enum.at(playables, -1), :infinity} # tsumogiri, or last playable tile
                t -> t
              end
          end
          state = Actions.play_tile(state, seat, discard, index, true)
          player = state.players[seat]
          if length(player.hand ++ player.draw) != hand_length do
            Logger.error("Failed to discard as #{seat}! State was:")
            RiichiAdvanced.LogControlState.print_game_state(%{game_state: state})
            state = Map.put(state, :win_source, nil)
            {:halt, {state, ai_state}}
          else
            state = Actions.advance_turn(state)
            if state.game_active do
              # empty the rest of our discards for performance
              state = put_in(state.players[seat].pond, [discard])
              state = put_in(state.players[seat].discards, [discard])
              # take the next player's draw and put it into our hand, then make it our turn again
              draw = state.players[state.turn].draw
              state = put_in(state.players[state.turn].draw, [])
              state = GameState.update_player(state, seat, &%{ &1 | hand: &1.hand ++ &1.draw, draw: draw })
              state = put_in(state.players[seat].last_discard, nil) # allow double discarding
              state = put_in(state.turn, seat)
              ai_state = Map.put(ai_state, :shanten, shanten)
              {:cont, {state, ai_state}}
            else
              {:halt, {state, ai_state}}
            end
          end
        end
      end)
      if Map.get(state, :win_source) != nil do
        {:halt, {state, ai_state}}
      else {:cont, {state, ai_state}} end
    end)

    if Map.get(state, :win_source) != nil do
      player = state.players[seat]
      %{
        state: state,
        hand: Utils.sort_tiles(player.hand) ++ player.draw,
        calls: player.calls,
        display_calls: RiichiAdvancedWeb.WinWindowComponent.process_calls(player.calls),
        win_source: win_source,
        seat: seat,
      }
    end
  end

  defp prepare_win(state, seat, tile, :draw), do: put_in(state.players[seat].draw, [tile])
  defp prepare_win(state, seat, tile, :discard) do
    payer = Utils.get_prev_player_turn(seat, state.available_seats)
    %{state | turn: payer}
    |> GameState.update_player(seat, &%{&1 | draw: []})
    |> GameState.update_player(payer, &%{&1 | pond: [tile], discards: [tile]})
    |> Actions.register_discard(payer, tile, true, true)
  end
  
  def handle_event("back", _assigns, socket) do
    socket = push_navigate(socket, to: ~p"/?nickname=#{socket.assigns.nickname}&lang=#{socket.assigns.lang}&ruleset=#{socket.assigns.ruleset}")
    {:noreply, socket}
  end

  def handle_event("double_clicked", _assigns, socket), do: {:noreply, socket}
  def handle_event("right_clicked", _assigns, socket), do: {:noreply, socket}
  def handle_event("change_language", %{"lang" => lang}, socket), do: {:noreply, assign(socket, :lang, lang)}
  def handle_event("switch_ruleset", %{"ruleset" => ruleset}, socket) do
    {:noreply, push_patch(socket, to: ~p"/trainer?ruleset=#{ruleset}&lang=#{socket.assigns.lang}&nickname=#{socket.assigns.nickname}")}
  end

  def handle_event("save_config", %{"value" => value}, socket), do: {:noreply, socket |> assign(:config, value) |> reload_rules()}

  def handle_event("toggle_mod", %{"mod" => mod, "enabled" => enabled}, socket) do
    enabled = enabled == "true"
    socket = assign(socket, :room_state, RoomState.toggle_mod(socket.assigns.room_state, mod, not enabled))
    {:noreply, reload_rules(socket)}
  end

  def handle_event("change_mod_config", assigns, socket) do
    %{"mod" => mod, "name" => name} = assigns
    ix = String.to_integer(assigns[name])
    socket = assign(socket, :room_state, RoomState.change_mod_config(socket.assigns.room_state, mod, name, ix))
    {:noreply, reload_rules(socket)}
  end

  def handle_event("toggle_category", %{"category" => category}, socket) do
    socket = assign(socket, :room_state, RoomState.toggle_category(socket.assigns.room_state, category))
    {:noreply, reload_rules(socket)}
  end

  def handle_event("reset_mods_to_default", _assigns, socket) do
    socket = assign(socket, :room_state, RoomState.reset_mods_to_default(socket.assigns.room_state))
    {:noreply, reload_rules(socket)}
  end

  def handle_event("randomize_mods", _assigns, socket) do
    socket = assign(socket, :room_state, RoomState.randomize_mods(socket.assigns.room_state))
    {:noreply, reload_rules(socket)}
  end

  def handle_event("import_mods", %{"mods" => mods_json}, socket) do
    case RoomState.decode_mods(mods_json) do
      nil -> {:reply, %{ok: false}, socket}
      mods ->
        socket = assign(socket, :room_state, RoomState.import_mods(socket.assigns.room_state, mods))
        {:reply, %{ok: true}, reload_rules(socket)}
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

  # for yaku_selection_component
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
    {:noreply, assign(socket, :state, %{socket.assigns.state | visible_screen: nil})}
  end

  def handle_event("submit_check", %{"new_hand" => _}, %{assigns: %{generating: false, rules_loading: false}} = socket) do
    %{state: state, hand_length: hand_length} = socket.assigns
    socket = socket
    |> assign(generating: true, question_error: false, state: %{state | visible_screen: nil})
    |> start_async(:load_generated_hand, fn -> generate_new_hand(state, hand_length) end)
    {:noreply, socket}
  end

  def handle_event("submit_check", %{"check" => _}, %{assigns: %{generating: false, correct: nil, hand: [_ | _]}} = socket) do
    %{state: state, seat: seat, yaku: yaku, minipoints: minipoints} = socket.assigns
    winner = state.winners[seat]
    values = fn yakus -> Map.new(yakus, fn {name, [value | _]} -> {name, value} end) end
    correct = values.(get_selected_yaku(yaku)) == values.(winner.yaku) and
      (winner.minipoints == 0 or winner.minipoints == minipoints)
    {:noreply, assign(socket, correct: correct, state: %{state | visible_screen: :winner})}
  end

  def handle_event(_event, _assigns, socket), do: {:noreply, socket}

  def handle_async(:load_generated_hand, {:ok, nil}, socket) do
    {:noreply, assign(socket, generating: false, question_error: true)}
  end

  def handle_async(:load_generated_hand, {:ok, result}, socket) do
    hand = Utils.strip_attrs(result.hand, :invisible)
    hand_str = Utils.serialize_hand(Enum.drop(hand, -1), result.calls, Enum.take(hand, -1))
    socket = socket
    |> assign(result)
    |> assign(generating: false, correct: nil, minipoints: 0, hand_str: hand_str, yaku: [])
    |> retrieve_yaku_lists()
    {:noreply, socket}
  end

  def handle_async(:load_generated_hand, {:exit, reason}, socket) do
    if socket.assigns.generating do
      Logger.error("Trainer failed to generate a hand: #{Exception.format_exit(reason)}")
      {:noreply, assign(socket, generating: false, question_error: true)}
    else
      {:noreply, socket}
    end
  end

  # :"ETS-TRANSFER" is sent when we inherit a new rules_ref
  def handle_info({:"ETS-TRANSFER", rules_ref, pid, _extra}, %{assigns: %{room_state: %{rules_pid: %Task{pid: pid}}}} = socket) do
    # make a clone after applying config
    ruleset = Rules.get(rules_ref, :ruleset, nil)
    # check if it's a different ruleset
    # reset mods and other state if so
    socket = if ruleset != socket.assigns.ruleset do
      socket = socket
      |> assign(:ruleset, ruleset)
      # get mod list
      default_mods = Rules.get(rules_ref, "default_mods", [])
      {mods, categories} = Rules.parse_available_mods(Rules.get(rules_ref, "available_mods", []), default_mods)
      # mock room state
      room_state = %{
        scoring_test: true,
        ruleset: ruleset,
        mods: mods,
        categories: categories,
        room_code: socket.assigns.uuid,
        rules_ref: rules_ref,
        rules_pid: nil,
      }
      socket = assign(socket, :room_state, RoomState.start_update_rules_task(room_state))
      socket
    else
      ruleset_json = Rules.get(rules_ref, :ruleset_json, nil)
      |> JQ.query_string_with_string!(ModLoader.convert_to_jq(socket.assigns.config))
      {:ok, rules_ref} = Rules.load_rules(ruleset_json, ruleset)

      # IO.puts("Dropping old rules_ref (length #{String.length(Rules.get(socket.assigns.rules_ref, :ruleset_json, "{}"))})")
      if socket.assigns.rules_ref != nil do :ets.delete(socket.assigns.rules_ref) end
      socket = assign(socket, :rules_ref, rules_ref)
      # IO.puts("Adding new rules_ref (length #{String.length(Rules.get(socket.assigns.rules_ref, :ruleset_json, "{}"))})")

      socket = retrieve_yaku_lists(socket)

      seats = Rules.available_seats(rules_ref)
      state = socket.assigns.state
      |> Map.put(:ruleset, ruleset)
      |> Map.put(:rules_ref, rules_ref)
      |> Map.put(:available_seats, seats)
      |> Map.put(:rules_text, %{})
      |> Map.put(:rules_text_order, [])
      |> Map.put(:players, Map.new(seats, fn seat -> {seat, %Player{}} end))
      |> Map.put(:marking, Map.new(seats, fn seat -> {seat, []} end))
      |> Actions.trigger_event("after_initialization", %{seat: :east}) # to populate rules tabs
      |> Actions.trigger_event("after_start", %{seat: :east}) # to populate tile alliases
      socket = assign(socket, state: state, rules_loading: false,
        hand_length: min(17, Rules.get(rules_ref, "starting_tiles", 13)))
      socket = assign(socket, :rules_text, state.rules_text)
      socket = assign(socket, :rules_text_order, state.rules_text_order)
      socket = assign(socket, :ruleset_json, Rules.get(rules_ref, :ruleset_json, "{}"))
      socket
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

  def handle_info(_info, socket), do: {:noreply, socket}

  def handle_params(params, _uri, socket) do
    socket = if connected?(socket) do
      switch_to_ruleset(socket, Map.get(params, "ruleset", socket.assigns.initial_ruleset))
    else socket end
    {:noreply, socket}
  end

  # since we call `after_start` and that might call actions like `draw`
  # which calls `GenServer.cast` with a message like `:calculate_playable_indices`
  # we need this to handle the message (i.e. not crash)
  def handle_cast(_msg, state), do: {:noreply, state}

end
