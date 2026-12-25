defmodule RiichiAdvancedWeb.GameComponents do
  alias RiichiAdvanced.Constants
  alias RiichiAdvanced.GameState
  alias RiichiAdvanced.GameState.Marking
  alias RiichiAdvanced.GameState.Rules
  alias RiichiAdvanced.Riichi
  alias RiichiAdvanced.Utils
  alias RiichiAdvancedWeb.GameActionTarget
  alias RiichiAdvancedWeb.HandComponent
  use Phoenix.Component
  use Gettext, backend: RiichiAdvancedWeb.Gettext
  import Phoenix.LiveView
  import RiichiAdvancedWeb.GamePanelComponents
  import RiichiAdvancedWeb.GameModalComponents
  import RiichiAdvancedWeb.Translations

  @short_auto_labels %{
    "Automatically sort your hand." => "Sort",
    "Automatically declare wins." => "Auto win",
    "Skip all calls except wins." => "Skip calls",
    "Automatically discard your drawn tile." => "Tsumogiri",
    "Automatically declare pei." => "Nuki",
    "Automatically declare nukidora." => "Nukidora",
    "Automatically declare all flowers." => "Auto flowers"
  }

  def on_mount(:default, params, _session, socket) do
    prefs = (get_connect_params(socket) || %{})["preferences"]
    prefs = if is_map(prefs), do: prefs, else: %{}
    nickname = Map.get(params, "nickname", prefs["nickname"])
    lang = Map.get(params, "lang", prefs["lang"])
    ruleset = Map.get(params, "ruleset", prefs["ruleset"])
    socket = socket
    |> assign(:lang, if(List.keymember?(Constants.langs(), lang, 1), do: lang, else: "en"))
    |> assign(:nickname, if(is_binary(nickname), do: nickname, else: ""))
    |> assign(:ruleset, if(List.keymember?(Constants.available_rulesets(), ruleset, 0), do: ruleset, else: "riichi"))
    |> assign(:client_settings, client_settings(prefs))
    |> attach_hook(__MODULE__, :handle_event, &handle_event/3)
    |> attach_hook(RiichiAdvancedWeb.GameModalComponents, :handle_event, &handle_modal_event/3)
    |> assign(waiting_on_timer: false, arrow_hovered: nil, yaku_hover_info: nil)
    {:cont, socket}
  end

  attr :state, :any, required: true
  attr :ruleset, :any, required: true
  attr :seat, :any, required: true
  attr :game_state, :any, required: true
  attr :viewer, :any, required: true
  attr :lang, :any, required: true
  attr :client_settings, :any, required: true
  attr :display_riichi_sticks, :any, required: true
  attr :display_honba, :any, required: true
  attr :waiting_on_timer, :any, required: true
  attr :arrow_hovered, :any, required: true
  attr :yaku_hover_info, :any, required: true
  attr :marking, :any, required: true
  attr :revealed_tiles, :any, required: true
  attr :loading, :any, required: true
  attr :messages, :any, required: true
  attr :messages_state, :any, required: true
  attr :interaction_state, :any, required: true
  attr :tutorial_state, :any, required: true
  attr :mobile_layout, :boolean, default: false
  attr :riichi_cut, :boolean, default: false
  attr :riichi_marking, :boolean, default: false
  attr :wait_preview, :map, default: nil
  attr :wait_assist, :any, default: nil
  attr :discard_hints, :map, default: %{}
  slot :inner_block
  slot :log_control
  def game_view(assigns) do
    assigns = assign(assigns, :extraction_calls, extraction_calls(assigns.state.rules_ref))
    tile_marking = if assigns.game_state, do: assigns.state.marking[assigns.seat], else: []
    assigns = assign(assigns, :tile_marking, tile_marking)
    assigns = assign(assigns, :action_target, action_target(assigns))
    hands = Map.new(assigns.state.players, fn {seat, player} ->
      {seat, hand_options(assigns, seat, player)}
    end)

    {layout_style, fixed_rack?} = mobile_layout_style(assigns)
    assigns = assign(assigns, hands: hands, mobile_layout_style: layout_style, fixed_rack?: fixed_rack?)
    assigns = assign(assigns, :display_wall, Rules.get(assigns.state.rules_ref, "display_wall", false))
    assigns = assign(assigns, :tiles_left, length(assigns.state.wall) - assigns.state.wall_index)
    riichi_value = Rules.get(assigns.state.rules_ref, "score_calculation", %{}) |> Map.get("riichi_value", 1)
    assigns = assign(assigns, :riichi_sticks, Utils.try_integer(assigns.state.pot / max(1, riichi_value)))
    assigns = assign(assigns, :rule_shortcuts, RiichiAdvancedWeb.RulesPopoverComponent.shortcuts(assigns.state.rules_text, assigns.state.rules_text_order))
    assigns = assign(assigns, :auto_buttons, assigns.state.players[assigns.seat].auto_buttons)
    assigns = assign(assigns, :auto_options, compact_auto_options(assigns.auto_buttons, assigns.ruleset, assigns.state.rules_ref, assigns.lang))
    assigns = assign(assigns, :auto_enabled, Enum.count(assigns.auto_options, &elem(&1, 3)))
    assigns = assign(assigns, :rail_furiten, assigns.mobile_layout and assigns.viewer == assigns.seat and
      "furiten" in assigns.state.players[assigns.seat].status and "furiten" in Rules.get(assigns.state.rules_ref, "shown_statuses", []))

    ~H"""
    <div
      id="container"
      class={[@ruleset == "minefield" && "minefield", @mobile_layout && "felt-game"]}
      style={@mobile_layout_style}
      data-fixed-rack={@fixed_rack?}
      data-riichi-cut={@mobile_layout and @riichi_cut}
      phx-hook="ClickListener"
    >
      <input id="mobile-zoom-checkbox" type="checkbox" class="mobile-zoom-checkbox" phx-update="ignore" data-game-display-toggle>
      <label for="mobile-zoom-checkbox">
        <svg xmlns="http://www.w3.org/2000/svg" width="100%" height="100%" stroke="#f4f0eb" fill="#f4f0eb" viewBox="0 0 24 24">
          <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M8 4H4m0 0v4m0-4 5 5m7-5h4m0 0v4m0-4-5 5M8 20H4m0 0v-4m0 4 5-5m7 5h4m0 0v-4m0 4-5-5"/>
        </svg>
        <svg xmlns="http://www.w3.org/2000/svg" width="100%" height="100%" stroke="#f4f0eb" fill="#f4f0eb" viewBox="0 0 24 24">
          <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5" d="M5 9h4m0 0V5m0 4L4 4m15 5h-4m0 0V5m0 4 5-5M5 15h4m0 0v4m0-4-5 5m15-5h-4m0 0v4m0-4 5 5"/>
        </svg>
      </label>
      <input id="tile-numbers-checkbox" type="checkbox" class="tile-numbers-checkbox" phx-update="ignore" data-game-display-toggle>
      <div class="game-board-frame">
        <div class="game-board">
          <.live_component
            :for={{seat, options} <- @hands}
            :if={seat != @seat}
            module={RiichiAdvancedWeb.HandComponent}
            {options}
          />
          <.live_component module={RiichiAdvancedWeb.PondComponent}
            id={"pond #{Utils.get_relative_seat(@seat, seat)}"}
            game_state={@game_state}
            direction={Utils.get_relative_seat(@seat, seat)}
            seat_turn?={seat == @state.turn}
            viewer_buttons?={not @mobile_layout and not Enum.empty?(@state.players[@seat].buttons)}
            response_index={case @action_target do {^seat, {:discard, index}} -> index; _ -> nil end}
            seat={seat}
            viewer={@viewer}
            pond={player.pond}
            riichi={"riichi" in player.status}
            saki={if Map.has_key?(@state, :saki) do @state.saki else nil end}
            marking={@tile_marking}
            felt_layout={@mobile_layout}
            four_rows?={Rules.get(@state.rules_ref, "four_rows_discards", false)}
            :for={{seat, player} <- @state.players} />
          <.live_component module={RiichiAdvancedWeb.CornerInfoComponent}
            id={"corner-info #{Utils.get_relative_seat(@seat, seat)}"}
            game_state={@game_state}
            seat={seat}
            viewer={@viewer}
            player={player}
            display_nickname={not @mobile_layout}
            kyoku={@state.kyoku}
            saki={if Map.has_key?(@state, :saki) do @state.saki else nil end}
            all_drafted={if Map.has_key?(@state, :saki) do RiichiAdvanced.GameState.Saki.check_if_all_drafted(@state) else nil end}
            num_players={length(@state.available_seats)}
            display_round_marker={Rules.get(@state.rules_ref, "display_round_marker", true)}
            always_east_round={Rules.get(@state.rules_ref, "always_east_round", false)}
            ai_thinking={@state.players[seat].ai_thinking}
            :for={{seat, player} <- @state.players} />
          <.live_component module={RiichiAdvancedWeb.BigTextComponent}
            id={"big-text #{Utils.get_relative_seat(@seat, seat)}"}
            game_state={@game_state}
            seat={seat}
            relative_seat={Utils.get_relative_seat(@seat, seat)}
            lang={@lang}
            big_text={player.big_text}
            :if={player.big_text != ""}
            :for={{seat, player} <- @state.players} />
          <.live_component module={RiichiAdvancedWeb.CompassComponent}
            id="compass"
            game_state={@game_state}
            seat={@seat}
            viewer={@viewer}
            turn={@state.turn}
            tiles_left={@tiles_left}
            kyoku={@state.kyoku}
            honba={@state.honba}
            riichi_sticks={@riichi_sticks}
            riichi={Map.new(@state.players, fn {seat, player} -> {seat, player.riichi_stick} end)}
            score={Map.new(@state.players, fn {seat, player} -> {seat, player.score} end)}
            display_riichi_sticks={@display_riichi_sticks}
            display_honba={@display_honba}
            score_e_notation={Rules.get(@state.rules_ref, "score_e_notation", false)}
            available_seats={@state.available_seats}
            felt_layout={@mobile_layout}
            display_round_marker={Rules.get(@state.rules_ref, "display_round_marker", true)}
            always_east_round={Rules.get(@state.rules_ref, "always_east_round", false)}
            lang={@lang}
            is_bot={Map.new([:east, :south, :west, :north], fn seat -> {seat, is_pid(Map.get(@state, seat))} end)} />
          <div class="game-results" :if={@state.visible_screen != nil or @state.error != nil}>
            <%= if @state.visible_screen != nil do %>
              <.win_window
                lang={@lang}
                client_settings={@client_settings}
                timer={@state.timer}
                waiting_on_timer={@waiting_on_timer}
                visible_screen={@state.visible_screen}
                winner={Map.get(@state.winners, Enum.at(@state.winner_seats, @state.winner_index), nil)}
                yaku_hover_info={@yaku_hover_info} />
              <.score_window
                lang={@lang}
                client_settings={@client_settings}
                seat={@seat}
                players={@state.players}
                winners={@state.winners}
                delta_scores={@state.delta_scores}
                delta_scores_reason={@state.delta_scores_reason}
                timer={@state.timer}
                arrow_hovered={@arrow_hovered}
                waiting_on_timer={@waiting_on_timer}
                visible_screen={@state.visible_screen}
                available_seats={@state.available_seats}
                txns={@state.txns}
                kyoku={@state.kyoku}
                next_dealer={@state.next_dealer}
                rules_ref={@state.rules_ref} />
              <.end_window
                lang={@lang}
                client_settings={@client_settings}
                players={@state.players}
                visible_screen={@state.visible_screen} />
            <% end %>
            <.error_window lang={@lang} error={@state.error} client_settings={@client_settings} :if={@state.error != nil}/>
          </div>
          <.live_component module={RiichiAdvancedWeb.ScryedTilesComponent}
            id="scryed-tiles"
            game_state={@game_state}
            viewer={@viewer}
            wall={@state.wall}
            wall_index={@state.wall_index}
            num_scryed_tiles={@state.players[@seat].num_scryed_tiles}
            named_scryed_tiles={Enum.map(@state.named_scryed_tiles, &GameState.from_named_tile(@state, %{seat: @seat}, &1))}
            marking={@tile_marking}
            :if={@game_state && (@state.players[@seat].num_scryed_tiles > 0 or not Enum.empty?(@state.named_scryed_tiles))} />
          <.live_component module={RiichiAdvancedWeb.DeclareYakuComponent}
            id="declare-yaku"
            game_state={@game_state}
            viewer={@viewer}
            yakus={Rules.get(@state.rules_ref, "declarable_yaku", [])}
            :if={@state.players[@seat].declared_yaku == []} />
          <div class="display-wall-hover game-bottom-element" :if={@display_wall and not @mobile_layout} phx-click="noop"><%= t(@lang, "Show wall") %></div>
          <.live_component module={RiichiAdvancedWeb.DisplayWallComponent}
            id="display-wall"
            edge_layout={@mobile_layout}
            lang={@lang}
            game_state={@game_state}
            viewer={@viewer}
            seat={@seat}
            kyoku={@state.kyoku}
            wall={@state.wall}
            dead_wall={@state.dead_wall}
            atop_wall={@state.atop_wall}
            wall_length={length(Rules.get(@state.rules_ref, "wall", []))}
            dice={@state.dice}
            dice_roll={Enum.sum(@state.dice)}
            wall_index={@state.wall_index}
            dead_wall_index={@state.dead_wall_index}
            revealed_tiles={@state.revealed_tiles}
            reserved_tiles={@state.reserved_tiles}
            drawn_reserved_tiles={@state.drawn_reserved_tiles}
            available_seats={@state.available_seats}
            :if={@display_wall} />
          <.auto_buttons
            :if={not @mobile_layout}
            buttons={@auto_buttons}
            rules_ref={@state.rules_ref}
            lang={@lang}
          />
          <div class="display-am-hand-hover game-bottom-element" phx-hover="hover_hand" phx-hover-off="hover_off_hand" phx-value-seat={@seat} :if={Rules.get(@state.rules_ref, "show_nearest_american_hand", false)}></div>
          <div class="display-am-hand-container" :if={Rules.get(@state.rules_ref, "show_nearest_american_hand", false) and @interaction_state.hovered_hand != nil}>
            <%= for %{am_match_definition: am_match_definition, arranged_hand: arranged_hand, difficulty: difficulty, yaku: yaku} <- @state.players[@interaction_state.hovered_hand].cache.closest_american_hands do %>
              <div class="display-am-hand" :if={arranged_hand}>
                <%= for tile <- arranged_hand do %>
                  <div class={Utils.get_tile_class(tile)}></div>
                <% end %>
                <div class="display-am-hand-info">
                  <%= yaku.display_name %>
                  (<%= yaku.value %> <span class="display-am-hand-type"><%= if yaku.concealed do %>c<% else %>x<% end %></span>)
                </div>
                <div class="display-am-hand-difficulty" :if={RiichiAdvanced.GameState.Debug.debug_am_difficulty() or Rules.get(@state.rules_ref, "debug_am_difficulty", false)}>
                  (difficulty <%= difficulty %>)
                </div>
              </div>
            <% end %>
          </div>
          {render_slot(@log_control)}
          <div class="big-text" :if={@loading}><%= t(@lang, "Loading...") %></div>
          <%= if RiichiAdvanced.GameState.Debug.debug_status() or Rules.get(@state.rules_ref, "debug_status", false) do %>
            <div class={["status-line", Utils.get_relative_seat(@seat, seat)]} :for={{seat, player} <- @state.players}>
              <div class="status-text" :for={status <- player.status}><%= status %></div>
              <div class="status-text" :for={{name, value} <- player.counters}><%= "#{name}: #{value}" %></div>
              <div class="status-text" :for={button_name <- player.buttons}><%= "[#{button_name}]" %></div>
              <div class="status-text" :if={not Enum.empty?(player.call_buttons)}><%= "{#{get_in(player.choice.name)}}" %></div>
              <div class="status-text" :if={Map.get(@state.marking, seat, []) != []}>
                <% [marked, needed] = Marking.num_marks_needed?(@state.marking[seat]) %>
                {"<marking #{marked}/#{needed}" <> if(Marking.confirmed?(@state.marking[seat], false), do: " confirmed>", else: ">")}
              </div>
            </div>
          <% else %>
            <div class={["status-line", Utils.get_relative_seat(@seat, seat)]} :for={{seat, player} <- @state.players}>
              <%= for status <- player.status, status in Rules.get(@state.rules_ref, "shown_statuses_public", []) or (seat == @viewer and status in Rules.get(@state.rules_ref, "shown_statuses", [])) do %>
                <div :if={not (@rail_furiten and seat == @viewer and status == "furiten")} class="status-text"><%= status %></div>
              <% end %>
              <%= for {name, value} <- player.counters, name in Rules.get(@state.rules_ref, "shown_statuses_public", []) or (seat == @viewer and name in Rules.get(@state.rules_ref, "shown_statuses", [])) do %>
                <div class="status-text"><%= "#{name}: #{value}" %></div>
              <% end %>
            </div>
          <% end %>
          <div class="tutorial-overlay" :if={@tutorial_state != nil}>
            <.live_component module={RiichiAdvancedWeb.TutorialOverlayComponent}
              id="tutorial-overlay"
              game_state={@game_state}
              ruleset={@ruleset}
              lang={@lang}
              waiting_for_click={@tutorial_state.waiting_for_click}
              play_scene={&send(self(), {:play_scene, &1})}
              await_click={&send(self(), {:await_click, &1})}
              force_event={&send(self(), {:force_event, &1, &2, &3})} />
          </div>
          <.live_component :if={not @mobile_layout} module={RiichiAdvancedWeb.RulesPopoverComponent} id="rules-popover" rules_text={@state.rules_text} rules_text_order={@state.rules_text_order} lang={@lang} />
        </div>
      </div>
      <.live_component
        :if={Map.has_key?(@hands, @seat)}
        module={RiichiAdvancedWeb.HandComponent}
        {@hands[@seat]}
      />
      <.felt_player_list :if={@mobile_layout} state={@state} seat={@seat} lang={@lang} />
      <div :if={not @mobile_layout and (not is_nil(@wait_assist) or @wait_preview != nil)} id="discard-wait-overlay" class="discard-wait-overlay" phx-hook="DiscardWaitOverlay">
        <.discard_analysis_panel
          :if={@wait_preview && match?([_ | _], @wait_preview.waits)}
          analysis={@wait_preview}
          lang={@lang}
        />
      </div>
      <div class="game-header">
        <div class="game-hud-left">
          <button
            :if={@mobile_layout and @display_wall}
            type="button"
            class="game-tool game-wall-button"
            data-game-wall-toggle
            aria-controls="game-wall-display"
            aria-pressed="false"
            aria-label={t(@lang, "Wall")}
            title={t(@lang, "Wall")}
          >
            <.game_icon name={:wall} />
          </button>
          <.live_component module={RiichiAdvancedWeb.RevealedTilesComponent}
            id="revealed-tiles"
            game_state={@game_state}
            viewer={@viewer}
            revealed_tiles={@revealed_tiles}
            label={@mobile_layout && t(@lang, "Revealed Tiles")}
            max_revealed_tiles={@state.max_revealed_tiles}
            marking={@tile_marking} />
        </div>
        <div class={["top-right-container", @mobile_layout && "game-hud-right"]}>
          <div class="game-hud-round">
            <.live_component module={RiichiAdvancedWeb.CenterpieceStatusBarComponent}
              id="centerpiece-status-bar"
              compact={@mobile_layout}
              lang={@lang}
              tiles_left={@tiles_left}
              honba={@state.honba}
              riichi_sticks={@riichi_sticks}
              display_riichi_sticks={@display_riichi_sticks}
              display_honba={@display_honba} />
            <.game_dice :if={@mobile_layout and @display_wall} dice={@state.dice} label={t(@lang, "Dice")} />
          </div>
          <.menu_buttons lang={@lang} back_button={true} log_button={true}
            client_settings={Map.merge(@client_settings, Rules.get(@state.rules_ref, "custom_style", %{}))}
            compact_game={@mobile_layout} wait_assist={@wait_assist} />
        </div>
        <div :if={not @mobile_layout} class="game-display-options">
          <label for="tile-numbers-checkbox" class="game-bottom-element">123</label>
        </div>
      </div>
      <nav :if={@mobile_layout} class="game-side-tools">
        <.game_panel_button
          :for={category <- @rule_shortcuts}
          controls="rules-popover"
          label={dt(@lang, category)}
          rule={category}
          icon={if category == "Rules", do: :book}
          icon_only={category == "Rules"}
          class="game-rule-shortcut"
        />
        <div :if={@auto_options != []} class="game-auto-row">
          <.game_panel_button controls="game-auto-panel" label={t(@lang, "Automatic actions")} icon={:sliders}>
            <span :if={@auto_enabled > 0} class="game-auto-count" aria-hidden="true">{@auto_enabled}</span>
          </.game_panel_button>
          <div id="game-auto-panel" class="game-auto" data-game-surface hidden tabindex="-1" role="group" aria-label={t(@lang, "Automatic actions")}>
            <div class="game-auto-options">
              <button
                :for={{name, label, description, enabled} <- @auto_options}
                type="button"
                class="game-tool game-auto-option"
                role="switch"
                aria-label={description}
                aria-checked={to_string(enabled)}
                title={description}
                phx-click="auto_button_toggled"
                phx-value-name={name}
                phx-value-enabled={to_string(enabled)}
              >
                <span>{label}</span>
              </button>
            </div>
            <details class="game-auto-info">
              <summary class="game-tool" aria-label={t(@lang, "Automatic action descriptions")} title={t(@lang, "Automatic action descriptions")}>
                <.game_icon name={:info} />
              </summary>
              <ul class="game-auto-descriptions">
                <li :for={{_name, _label, description, _enabled} <- @auto_options}>{description}</li>
              </ul>
            </details>
          </div>
        </div>
        <div id="discard-wait-slot" class="game-wait-slot" phx-hook="DiscardWaitOverlay">
          <span :if={@rail_furiten and is_nil(@wait_preview)} class="discard-wait-preview" role="status">{t(@lang, "Furiten")}</span>
          <.discard_analysis_panel
            :if={not is_nil(@wait_assist) and @wait_preview && match?([_ | _], @wait_preview.waits)}
            analysis={@wait_preview}
            lang={@lang}
          />
        </div>
      </nav>
      <.wait_score_panel
        :if={@mobile_layout and @wait_preview && @wait_preview[:score]}
        score={@wait_preview.score}
        title={if @riichi_cut, do: t(@lang, "Before riichi"), else: t(@lang, "Win estimate")}
        lang={@lang}
      />
      <.live_component
        :if={@mobile_layout and @rule_shortcuts != []}
        module={RiichiAdvancedWeb.RulesPopoverComponent}
        id="rules-popover"
        panel_mode={true}
        rules_text={@state.rules_text}
        rules_text_order={@state.rules_text_order}
        lang={@lang}
      />
      <div class="game-actions" :if={@viewer != :spectator} aria-busy={to_string(@interaction_state.hide_buttons)}>
        <div class="buttons" :if={not @interaction_state.hide_buttons and @state.players[@seat].declared_yaku != []}>
          <%= if @marking and not Enum.empty?(@tile_marking) do %>
            <button class="button" phx-cancellable-click="confirm_marked_objects" :if={Keyword.has_key?(@tile_marking, :needs_confirm)}><%= t(@lang, "Confirm") %></button>
            <button class="button" phx-cancellable-click="clear_marked_objects" :if={Marking.num_objects_needed(@tile_marking) > 1}><%= t(@lang, "Clear") %></button>
            <button class="button" phx-cancellable-click="cancel_marked_objects" :if={Keyword.get(@tile_marking, :cancellable)}>
              {if @riichi_marking, do: t(@lang, "Cancel riichi"), else: t(@lang, "Cancel")}
            </button>
          <% else %>
            <%= if not Enum.empty?(@state.players[@seat].call_buttons) do %>
              <%= if Enum.all?(@state.players[@seat].call_buttons, fn {called_tile, _choices} -> called_tile != "saki" end) do %>
                <button class="button" phx-cancellable-click="cancel_call_buttons"><%= t(@lang, "Cancel") %></button>
              <% end %>
            <% else %>
              <%= for button <- @state.players[@seat].buttons, button_display_name <- [dt(@lang, get_button_name(@state.rules_ref, button))] do %>
                <button class={["button", String.length(button_display_name) >= 40 && "small-text"]} phx-cancellable-click="button_clicked" phx-hover="hover_button" phx-hover-off="hover_off_button" phx-value-name={button}><%= button_display_name %></button>
              <% end %>
            <% end %>
          <% end %>
        </div>
        <div class="call-buttons-container">
          <%= for {called_tile, choices} <- @state.players[@seat].call_buttons do %>
            <%= if not Enum.empty?(choices) do %>
              <div class="call-buttons">
                <%= if called_tile != "saki" do %>
                  <%= if called_tile != nil and not match?({_, {:discard, _}}, @action_target) do %>
                    <div class={["tile", Utils.strip_attrs(called_tile)]}></div>
                    <div class="call-button-separator"></div>
                  <% end %>
                  <%= for choice <- choices do %>
                    <button class="call-button" phx-cancellable-click="call_button_clicked" phx-value-tile={Utils.strip_attrs(called_tile)} phx-value-choice={Enum.join(Utils.strip_attrs(choice), ",")}>
                    <%= for tile <- choice do %>
                      <div class={["tile", Utils.strip_attrs(tile)]}></div>
                    <% end %>
                    </button>
                  <% end %>
                <% else %>
                  <%= for choice <- choices do %>
                    <button class="call-button" phx-cancellable-click="saki_card_clicked" phx-value-choice={choice}>
                    <%= for card <- choice do %>
                      <div class={["saki-card", @state.saki.version, card]}></div>
                    <% end %>
                    </button>
                  <% end %>
                <% end %>
              </div>
            <% end %>
          <% end %>
        </div>
      </div>
      <%= if @viewer != :spectator do %>
        <.live_component module={RiichiAdvancedWeb.HandPianoComponent}
          id="hand-piano-component"
          hand={@state.players[@seat].hand ++ @state.players[@seat].draw}
          num_hand_keys={length(@state.players[@seat].hand)}
          num_draw_keys={length(@state.players[@seat].draw)}
          game_state={@game_state}
          seat={@seat}
          viewer={@viewer}
          marking={@tile_marking}
          your_turn?={@seat == @state.turn}
          playable_indices={@interaction_state.playable_indices}
          play_tile={&send(self(), {:play_tile, &1, false})}
          mark_tile={&send(self(), {:mark_tile, @seat, &1, &2})}
          unmark_tile={&send(self(), {:unmark_tile, @seat, &1, &2})}
          hover={&send(self(), {:hover, &1})}
          hover_off={fn -> send(self(), :hover_off) end}
          selected_index={@interaction_state.selected_index} />
      <% end %>
      <.live_component module={RiichiAdvancedWeb.MessagesComponent} id="messages" messages={@messages} messages_state={@messages_state} lang={@lang} panel_mode={@mobile_layout} />
      <div class="ruleset game-bottom-element">
        <div class="ruleset-text"><%= t(@lang, "Ruleset:") %></div>
        <textarea readonly><%= Rules.get(@state.rules_ref, :ruleset_json) %></textarea>
      </div>
    </div>
    """
  end

  attr :analysis, :map, required: true
  attr :lang, :string, required: true
  defp discard_analysis_panel(assigns) do
    common_label = case Enum.uniq_by(assigns.analysis.waits, &elem(&1, 2)) do
      [{_, _, label}] -> label
      _ -> nil
    end

    {icon, description} = case assigns.analysis.kind do
      :effective_draws -> {:arrow_up_right, t(assigns.lang, "Effective draws")}
      :waits -> {:target, t(assigns.lang, "Ready Hand")}
    end

    assigns = assign(assigns, common_label: common_label, analysis_icon: icon, analysis_description: description)

    ~H"""
    <div
      id="discard-wait-preview"
      class="discard-wait-preview"
      role="status"
      aria-label={t(@lang, "Estimated unseen")}
    >
      <div class="discard-wait-tiles">
        <span class="discard-wait-icon" title={@analysis_description} role="img" aria-label={@analysis_description}>
          <.game_icon name={@analysis_icon} />
        </span>
        <span :if={@common_label} class="discard-wait-label">{wait_label(@lang, @common_label)}</span>
        <span :if={@analysis.kind == :effective_draws and length(@analysis.waits) > 1}
          class="discard-wait-label" title={t(@lang, "Estimated unseen")}>
          {t(@lang, "total")} {Enum.sum(for {_, count, _} <- @analysis.waits, do: count)}
        </span>
        <.dynamic_tag
          :for={{{tile, count, label}, index} <- Enum.with_index(@analysis.waits)}
          tag_name={if @analysis[:details?], do: "button", else: "div"}
          class={["discard-wait-tile", count == 0 && "discard-wait-exhausted"]}
          data-wait-score-control={if @analysis[:details?], do: ""}
          {if @analysis[:details?], do: %{type: "button"}, else: %{}}
          phx-click={if @analysis[:details?], do: "preview_win_score"}
          phx-value-index={if @analysis[:details?], do: index}
          phx-value-request={if @analysis[:details?], do: @analysis.request_id}
          aria-pressed={if @analysis[:details?], do: to_string(match?(%{tile: ^tile}, @analysis[:score]))}
          aria-label={if @analysis[:details?], do: "#{t(@lang, "Win estimate")}, #{Utils.tile_to_string(tile)}, #{count}"}
        >
          <div class={Utils.get_tile_class(tile)} role="img" aria-label={Utils.tile_to_string(tile)}></div>
          <span>{count}</span>
          <span :if={label && !@common_label} class="discard-wait-label">{wait_label(@lang, label)}</span>
        </.dynamic_tag>
      </div>
    </div>
    """
  end

  defp wait_label(lang, "Self-Draw"), do: t(lang, "Tsumo only")
  defp wait_label(lang, "Atozuke"), do: t(lang, "Atozuke Nashi")
  defp wait_label(lang, {:min_han, minimum}), do: "≥#{minimum} #{t(lang, "Han")}"
  defp wait_label(lang, label), do: t(lang, label)

  attr :score, :map, required: true
  attr :title, :string, required: true
  attr :lang, :string, required: true
  defp wait_score_panel(assigns) do
    ~H"""
    <section id="wait-score-details" class="game-panel game-wait-score" data-wait-score-control aria-labelledby="wait-score-heading">
      <header class="game-panel-header">
        <h2 id="wait-score-heading">{@title}</h2>
        <div class="wait-score-tile">
          <div class={Utils.get_tile_class(@score.tile)} role="img" aria-label={Utils.tile_to_string(@score.tile)}></div>
          <span :if={not is_nil(@score.count)} aria-label={"#{t(@lang, "Estimated unseen")} #{@score.count}"}>{@score.count}</span>
        </div>
        <button type="button" class="game-panel-close" phx-click="close_wait_score" aria-label={t(@lang, "Close")}>
          <.game_icon name={:close} />
        </button>
      </header>
      <div class="game-panel-body" aria-live="polite">
        <%= if is_map(@score.result) do %>
          <div class="wait-score-methods">
            <.wait_score_method title={t(@lang, "Ron")} result={@score.result.ron} lang={@lang} />
            <.wait_score_method title={t(@lang, "Tsumo")} result={@score.result.tsumo} lang={@lang} />
          </div>
          <small class="wait-score-note">{t(@lang, "Excludes conditional yaku, ura dora, honba and riichi sticks.")}</small>
        <% else %>
          <p>{wait_score_status(@lang, @score.result)}</p>
        <% end %>
      </div>
    </section>
    """
  end

  attr :title, :string, required: true
  attr :result, :any, required: true
  attr :lang, :string, required: true
  defp wait_score_method(assigns) do
    ~H"""
    <div>
      <div class="wait-score-method-title">
        <b>{@title}</b>
        <strong :if={is_map(@result) and @result.points}>{Utils.try_integer(@result.points)}</strong>
      </div>
      <%= if is_map(@result) do %>
        <div class="wait-score-summary">
          {display_points(@lang, @result.total)}
          <span :if={@result.fu > 0}>{@result.fu} {t(@lang, "Fu")}</span>
        </div>
        <ul>
          <li :for={{name, value} <- @result.yaku}>
            <span>{dt(@lang, name)}</span>
            <span>{display_points(@lang, value)}</span>
          </li>
        </ul>
        <small :if={is_nil(@result.points)}>{t(@lang, "Points unavailable")}</small>
      <% else %>
        <p>{wait_score_status(@lang, @result)}</p>
      <% end %>
    </div>
    """
  end

  defp wait_score_status(lang, nil), do: t(lang, "Loading...")
  defp wait_score_status(lang, :furiten), do: t(lang, "Furiten")
  defp wait_score_status(lang, :no_yaku), do: t(lang, "No Yaku")
  defp wait_score_status(lang, :below_minimum), do: t(lang, "Below the minimum score")
  defp wait_score_status(lang, :unsupported), do: t(lang, "Win estimates are unavailable for these rules.")
  defp wait_score_status(lang, :unknown), do: t(lang, "Points unavailable")

  defp auto_buttons(assigns) do
    ~H"""
    <div class="auto-buttons game-bottom-element">
      <%= for {{name, desc, checked, _}, i} <- Enum.with_index(@buttons) do %>
        <% id = "auto-button-" <> name %>
        <input id={id} type="checkbox" class="auto-button" phx-click="auto_button_toggled" phx-value-name={name} phx-value-enabled={if checked do "true" else "false" end} checked={checked}>
        <label for={id} title={desc} data-name={t(@lang, get_auto_button_name(@rules_ref, name))} tabindex={i}><%= Rules.get(@rules_ref, "auto_buttons", %{})[name]["display_name"] %></label>
      <% end %>
    </div>
    """
  end

  attr :state, :any, required: true
  attr :seat, :atom, required: true
  attr :lang, :string, required: true
  defp felt_player_list(assigns) do
    seats = for direction <- [:self, :shimocha, :toimen, :kamicha],
                seat = Utils.get_seat(assigns.seat, direction),
                seat in assigns.state.available_seats,
                do: {direction, seat}
    assigns = assign(assigns, :seats, seats)

    ~H"""
    <ul :if={@seats != []} class="felt-player-list" role="list" aria-label={t(@lang, "Player")}>
      <li :for={{direction, seat} <- @seats} data-seat={direction} aria-current={@state.turn == seat && "true"}>
        <% player = @state.players[seat] %>
        <% wind = Utils.get_wind_name(Riichi.get_seat_wind(@state.kyoku, seat, @state.available_seats)) %>
        <% bot? = is_pid(Map.get(@state, seat)) %>
        <% nickname = player.nickname || "" %>
        <% nickname = if bot?, do: String.replace_suffix(nickname, " (AI)", ""), else: nickname %>
        <span class="felt-player-wind">{wind}</span>
        <span class="felt-player-name">
          <span class="felt-player-nickname" title={nickname}>
            {if nickname == "", do: "—", else: nickname}
          </span>
          <span :if={bot?} class="felt-player-bot">AI</span>
        </span>
        <span class="felt-player-score">{player.score}</span>
      </li>
    </ul>
    """
  end

  defp hand_options(assigns, seat, player) do
    state = assigns.state

    %{
      id: "hand #{Utils.get_relative_seat(assigns.seat, seat)}",
      game_state: assigns.game_state,
      revealed?: assigns.viewer == seat or player.hand_revealed or state.log_seeking_mode,
      your_hand?: assigns.viewer == seat,
      your_turn?: assigns.seat == state.turn,
      seat: seat,
      viewer: assigns.viewer,
      lang: assigns.lang,
      reserve_draw_slot?: seat != assigns.seat and player.draw == [] and (state.turn != seat or not state.awaiting_discard),
      response_target: case assigns.action_target do {^seat, target} -> target; _ -> nil end,
      extraction_calls: assigns.extraction_calls,
      felt_layout?: assigns.mobile_layout,
      hand: player.hand,
      draw: player.draw,
      calls: player.calls,
      aside: player.aside,
      status: player.status,
      saki: Map.get(state, :saki),
      marking: assigns.tile_marking,
      riichi_marking: assigns.riichi_marking and seat == assigns.seat,
      called_tile: if(assigns.viewer == seat, do: assigns.interaction_state.hovered_called_tile),
      call_choice: if(assigns.viewer == seat, do: assigns.interaction_state.hovered_call_choice),
      playable_indices: assigns.interaction_state.playable_indices,
      discard_hints: if(assigns.viewer == seat, do: assigns.discard_hints, else: %{}),
      selected_index: assigns.interaction_state.selected_index,
      preplayed_index: assigns.interaction_state.preplayed_index,
      dead_hand_buttons: Rules.get(state.rules_ref, "dead_hand_buttons", false),
      dead_hand?: "dead_hand" in player.status,
      force_play_tile: &send(self(), {:play_tile, &1, true}),
      mark_tile: &send(self(), {:mark_tile, seat, &1, &2}),
      unmark_tile: &send(self(), {:unmark_tile, seat, &1, &2}),
      hover: &send(self(), {:hover, &1}),
      hover_off: fn -> send(self(), :hover_off) end,
      reindex_hand: &send(self(), {:reindex_hand, &1, &2})
    }
  end

  defp mobile_layout_style(%{
         mobile_layout: true,
         seat: seat,
         state: state,
         extraction_calls: extraction_calls
       }) do
    player = state.players[seat]
    starting_capacity = Rules.get(state.rules_ref, "starting_tiles", 13) + 1
    drawn = length(player.draw)
    # A full hand awaiting a discard (including after a call) already occupies its draw slot.
    draw_slots =
      if state.turn == seat and state.awaiting_discard, do: drawn, else: max(1, drawn)

    rack_tiles = max(1, length(player.hand) + draw_slots)
    melds = Enum.reject(player.calls, fn {name, _tiles} -> name in Riichi.flower_names() end)

    exposures =
      HandComponent.exposed_tile_groups(%{
        calls: player.calls,
        extraction_calls: extraction_calls
      })

    bonus_tiles = Enum.sum(for {kind, tiles} <- exposures, kind != "north", do: length(tiles))

    # Express the horizontal space occupied by a call in upright tile widths.
    # Consecutive sideways tiles stack above the first sideways tile.
    meld_width = Enum.sum(Enum.map(melds, fn {_name, tiles} ->
      tiles
      |> Enum.chunk_by(&Utils.has_attr?(&1, ["sideways"]))
      |> Enum.map(fn [tile | _] = run ->
        if Utils.has_attr?(tile, ["sideways"]), do: 4 / 3, else: length(run)
      end)
      |> Enum.sum()
    end))

    hand_capacity = max(starting_capacity, rack_tiles)
    meld_units = 0.65 * (meld_width + length(player.aside))
    meld_groups = length(melds) + if(player.aside == [], do: 0, else: 1)
    meld_spacing = 5 * max(0, meld_groups - 1) + if(player.aside == [], do: 0, else: 5)
    meld_slots = hand_capacity - rack_tiles
    # Some variants can keep extra public tiles alongside a full rack. Use the
    # wrapping layout when their melds don't fit the reserved track at 22px.
    fixed_rack? = meld_slots >= meld_units and (meld_slots - meld_units) * 22 + meld_slots >= meld_spacing

    units = rack_tiles + meld_units + 0.53 * bonus_tiles
    groups = Enum.count([melds != [] || player.aside != [], bonus_tiles > 0], & &1)
    # Include tray padding and the drawn-tile gap as well as the gaps within each row.
    spacing = 24 + rack_tiles + 10 * groups + 5 * length(melds) + 3 * bonus_tiles
    style = "--hand-capacity: #{hand_capacity}; --felt-rack-tiles: #{rack_tiles}; " <>
      "--felt-hand-units: #{units}; --felt-hand-spacing: #{spacing}px; " <>
      "--felt-seat-count: #{length(state.available_seats)}"

    {style, fixed_rack?}
  end

  defp mobile_layout_style(_assigns), do: {nil, false}

  defp extraction_calls(rules_ref) do
    for {name, button} <- Rules.get(rules_ref, "buttons", %{}),
        Map.get(button, "msg_name", name) in ["pei", "nukidora"],
        do: Map.get(button, "call_name", name)
  end

  defp action_target(%{mobile_layout: true, viewer: seat, seat: seat, marking: false} = assigns) do
    state = assigns.state
    player = state.players[seat]
    if player.declared_yaku != [] and
         (not assigns.interaction_state.hide_buttons or not Enum.empty?(player.call_buttons)) do
      GameActionTarget.for_player(state, seat)
    end
  end

  defp action_target(_assigns), do: nil

  defp get_button_name(_rules_ref, "skip"), do: "Skip"
  defp get_button_name(rules_ref, name) do
    buttons = Rules.get(rules_ref, "buttons", %{})
    case buttons[name]["display_name"] do
      "Pei" when name == "flower" -> "Nuki"
      label -> label || "Button"
    end
  end
  defp get_auto_button_name(rules_ref, name) do
    auto_buttons = Rules.get(rules_ref, "auto_buttons", %{})
    get_in(auto_buttons[name]["display_name"]) || ""
  end

  defp compact_auto_options(buttons, ruleset, rules_ref, lang) do
    sort = Rules.get(rules_ref, "auto_buttons", %{})["_1_auto_sort"]
    hide_sort? = ruleset in ["riichi", "sanma"] and match?(%{"enabled_at_start" => true, "actions" => [["sort_hand"]]}, sort)

    for {name, desc, enabled, _default} <- buttons, not (hide_sort? and name == "_1_auto_sort") do
      description = desc || get_auto_button_name(rules_ref, name)
      {name, dt(lang, Map.get(@short_auto_labels, description, description)), dt(lang, description), enabled}
    end
  end

  attr :back_button, :boolean, default: false
  attr :log_button, :boolean, default: false
  attr :client_settings, :map, default: %{}
  attr :lang, :string, required: true
  attr :compact_game, :boolean, default: false
  attr :wait_assist, :any, default: nil
  slot :inner_block
  def menu_buttons(assigns) do
    ~H"""
    <div class={["menu-buttons", @compact_game && "game-toolbar"]}>
      <.live_component module={RiichiAdvancedWeb.CustomStyleComponent} id="custom-style" style={@client_settings}/>
      <%= if @compact_game do %>
        <.game_panel_button controls="game-tools-menu" label={t(@lang, "More")} class="game-toolbar-more">
          <.game_icon name={:more} />
        </.game_panel_button>
        <.game_panel id="game-tools-menu" title={t(@lang, "More")} lang={@lang} class="game-menu game-tools-menu" show_header={false}>
          <.language_picker lang={@lang} labelled={true} />
          <div class="game-menu-primary">
            <button :if={not is_nil(@wait_assist)} type="button" class="game-option" role="switch"
              aria-label={t(@lang, "Wait preview")} aria-checked={to_string(@wait_assist)} phx-click="toggle_wait_assist">
              <.game_icon name={:preview} /><span>{game_menu_label(@lang, "Wait preview")}</span>
            </button>
            <.game_panel_button controls="game-leave-panel" label={t(@lang, "Leave game")} class="game-option game-option-leave" icon={:leave}>
              <span>{game_menu_label(@lang, "Leave game")}</span>
            </.game_panel_button>
          </div>
          <div class="game-menu-secondary">
            <.game_panel_button controls="messages" label={t(@lang, "Game messages")} class="game-option" icon={:messages}>
              <span>{game_menu_label(@lang, "Game messages")}</span>
            </.game_panel_button>
            <button type="button" class="game-option" phx-click="log" aria-label={t(@lang, "Copy replay")}>
              <.game_icon name={:copy} /><span>{game_menu_label(@lang, "Copy replay")}</span>
            </button>
          </div>
          <textarea id="game-log-copy" data-game-log-copy phx-update="ignore" rows="2" readonly hidden aria-label={t(@lang, "Copy replay")}></textarea>
        </.game_panel>
        <.game_panel id="game-leave-panel" title={t(@lang, "Leave game")} lang={@lang} class="game-menu">
          <p>{t(@lang, "Return to the room?")}</p>
          <div class="game-confirm-buttons">
            <button type="button" class="game-option" data-close-game-panel>{t(@lang, "Cancel")}</button>
            <button type="button" class="game-option game-option-leave" phx-click="back">
              <.game_icon name={:leave} />{t(@lang, "Leave game")}
            </button>
          </div>
        </.game_panel>
      <% else %>
        <input id="show-client-settings-checkbox" type="checkbox" class="show-client-settings-checkbox" phx-update="ignore">
        <label for="show-client-settings-checkbox" class="button">
          <svg xmlns="http://www.w3.org/2000/svg" width="100%" height="100%" fill="none" viewBox="0 0 24 24">
            <path stroke="black" stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M21 13v-2a1 1 0 0 0-1-1h-.757l-.707-1.707.535-.536a1 1 0 0 0 0-1.414l-1.414-1.414a1 1 0 0 0-1.414 0l-.536.535L14 4.757V4a1 1 0 0 0-1-1h-2a1 1 0 0 0-1 1v.757l-1.707.707-.536-.535a1 1 0 0 0-1.414 0L4.929 6.343a1 1 0 0 0 0 1.414l.536.536L4.757 10H4a1 1 0 0 0-1 1v2a1 1 0 0 0 1 1h.757l.707 1.707-.535.536a1 1 0 0 0 0 1.414l1.414 1.414a1 1 0 0 0 1.414 0l.536-.535 1.707.707V20a1 1 0 0 0 1 1h2a1 1 0 0 0 1-1v-.757l1.707-.708.536.536a1 1 0 0 0 1.414 0l1.414-1.414a1 1 0 0 0 0-1.414l-.535-.536.707-1.707H20a1 1 0 0 0 1-1Z"/>
            <path stroke="black" stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z"/>
          </svg>
        </label>
        <div class="client-settings-container" id="client-settings">
          <form class="client-settings" phx-change="change_client_settings">
            <%= t(@lang, "Color") %>:
            <select name="tile_back_color">
              <option :for={{name, color, _} <- Constants.tile_colors()} value={color}
                selected={color == @client_settings["tile_back_color"]}>{dt(@lang, name)}</option>
            </select>
            <br>
            <%= t(@lang, "Table") %>:
            <select :for={{field, i} <- [{"tablecloth_color", 1}, {"tablecloth_color_2", 2}]} name={field}>
              <option value="" selected={is_nil(@client_settings[field])}><%= t(@lang, "None") %></option>
              <option :for={colors <- Constants.tablecloth_colors()} value={elem(colors, i)}
                selected={elem(colors, i) == @client_settings[field]}>{dt(@lang, elem(colors, 0))}</option>
            </select>
          </form>
        </div>
        <button class="language-dropdown-container">
          <.language_picker lang={@lang} labelled={false} />
          <div>
            <svg xmlns="http://www.w3.org/2000/svg" width="100%" height="100%" stroke="#000000" fill="#f4f0eb" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="m13 19 3.5-9 3.5 9m-6.125-2h5.25M3 7h7m0 0h2m-2 0c0 1.63-.793 3.926-2.239 5.655M7.5 6.818V5m.261 7.655C6.79 13.82 5.521 14.725 4 15m3.761-2.345L5 10m2.761 2.655L10.2 15"/>
            </svg>
          </div>
        </button>
        {render_slot(@inner_block)}
        <button :if={@back_button} class="back" phx-cancellable-click="back">{t(@lang, "Back")}</button>
        <button :if={@log_button} class="log" phx-cancellable-click="log">{t(@lang, "Copy replay")}</button>
      <% end %>
    </div>
    """
  end

  defp language_picker(assigns) do
    ~H"""
    <form class="language-dropdown" phx-change="change_language">
      <label :if={@labelled} for="language-dropdown">
        <.game_icon name={:language} /><span>{t(@lang, "Language")}</span>
      </label>
      <select id="language-dropdown" name="lang" aria-label={t(@lang, "Language")} data-remember-preference>
        <option :for={{name, code} <- Constants.langs()} value={code} selected={code == @lang}>{name}</option>
      </select>
    </form>
    """
  end

  defp client_settings(prefs) do
    for {key, colors, index} <- [{"tile_back_color", Constants.tile_colors(), 1},
                                 {"tablecloth_color", Constants.tablecloth_colors(), 1},
                                 {"tablecloth_color_2", Constants.tablecloth_colors(), 2}],
        List.keymember?(colors, prefs[key], index), into: %{}, do: {key, prefs[key]}
  end

  defp handle_event("change_client_settings", params, socket) do
    settings = client_settings(params)
    {:halt, socket |> assign(:client_settings, settings) |> push_event("save-client-settings", settings)}
  end
  defp handle_event("change_language", _, %{view: RiichiAdvancedWeb.GameLive} = socket), do: {:cont, socket}
  defp handle_event("change_language", %{"lang" => lang}, socket), do: {:halt, assign(socket, :lang, lang)}
  defp handle_event(_event, _assigns, socket), do: {:cont, socket}
end
