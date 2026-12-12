defmodule RiichiAdvancedWeb.TrainerLive do
  alias RiichiAdvanced.AIPlayer
  alias RiichiAdvanced.Constants
  alias RiichiAdvanced.GameState
  alias RiichiAdvanced.GameState.Actions
  alias RiichiAdvanced.GameState.American
  alias RiichiAdvanced.GameState.Buttons
  alias RiichiAdvanced.GameState.Conditions
  alias RiichiAdvanced.GameState.Kyoku
  alias RiichiAdvanced.GameState.Rules
  alias RiichiAdvanced.GameState.Scoring
  alias RiichiAdvanced.Match
  alias RiichiAdvanced.Riichi
  alias RiichiAdvanced.Utils
  alias RiichiAdvancedWeb.ScoringTestLive
  use RiichiAdvancedWeb, :live_view
  import RiichiAdvancedWeb.GameComponents
  import RiichiAdvancedWeb.Translations
  require Logger

  def mount(_params, session, socket) do
    socket = socket
    |> ScoringTestLive.init_practice(session, "trainer")
    |> assign(initial_ruleset: socket.assigns.ruleset, rules_loading: true,
      question_error: false, correct: nil, display_calls: [])
    {:ok, socket}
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
                <option value={ruleset} selected={ruleset == @room_state.ruleset}><%= dt(@lang, name) %></option>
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
          <.live_component :if={@ruleset} module={RiichiAdvancedWeb.ModSelectionComponent}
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

  defp switch_to_ruleset(socket, ruleset) do
    ruleset = if ruleset != "custom" and List.keymember?(Constants.available_rulesets(), ruleset, 0), do: ruleset, else: "riichi"
    if socket.assigns.rules_ref == nil or ruleset != socket.assigns.room_state.ruleset do
      socket |> reset_question() |> ScoringTestLive.switch_to_ruleset(ruleset)
    else
      socket
    end
  end

  defp reset_question(socket) do
    socket
    |> cancel_async(:load_generated_hand)
    |> assign(rules_loading: true, generating: false, correct: nil, question_error: false,
      hand: [], calls: [], display_calls: [], hand_str: "", minipoints: 0,
      state: %{socket.assigns.state | visible_screen: nil})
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
  def handle_event("switch_ruleset", %{"ruleset" => ruleset}, socket) do
    {:noreply, push_patch(socket, to: ~p"/trainer?ruleset=#{ruleset}&lang=#{socket.assigns.lang}&nickname=#{socket.assigns.nickname}")}
  end

  def handle_event(event, params, socket)
      when event in ~w(save_config toggle_mod change_mod_config toggle_category reset_mods_to_default randomize_mods import_mods) do
    case ScoringTestLive.handle_event(event, params, socket) do
      {:noreply, socket} -> {:noreply, reset_question(socket)}
      {:reply, %{ok: true} = reply, socket} -> {:reply, reply, reset_question(socket)}
      error -> error
    end
  end

  def handle_event(event, params, socket)
      when event in ~w(export_mods toggle_yaku change_yaku_value clear_yaku change_minipoints_value) do
    ScoringTestLive.handle_event(event, params, socket)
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
    correct = values.(ScoringTestLive.get_selected_yaku(yaku)) == values.(winner.yaku) and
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
    |> ScoringTestLive.retrieve_yaku_lists("Fu")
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

  def handle_info({:"ETS-TRANSFER", rules_ref, pid, _}, %{assigns: %{room_state: %{rules_pid: %Task{pid: pid}}}} = socket) do
    ruleset = Rules.get(rules_ref, :ruleset)
    if ruleset != socket.assigns.ruleset do
      {:noreply, ScoringTestLive.load_default_mods(socket, ruleset, rules_ref)}
    else
      {:noreply, socket |> ScoringTestLive.load_scoring_rules(rules_ref, "Fu") |> assign(:rules_loading, false)}
    end
  end

  def handle_info({:"ETS-TRANSFER", rules_ref, _pid, _extra}, socket) do
    :ets.delete(rules_ref)
    {:noreply, socket}
  end

  def handle_info(%{event: "messages_updated"} = message, socket), do: ScoringTestLive.handle_info(message, socket)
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
