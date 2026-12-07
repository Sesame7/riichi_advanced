# all interactive bits that won't matter in log view
defmodule RiichiAdvancedWeb.GameLive.InteractionState do
  defstruct [
    selected_index: nil,
    pending_riichi_button: nil,
    hovered_called_tile: nil,
    hovered_call_choice: nil,
    hovered_hand: nil,
    playable_indices: [],
    preplayed_index: nil,
    hide_buttons: false # used to hide buttons on the client side after clicking one
  ]
end

defmodule RiichiAdvancedWeb.GameLive.Tutorial do
  defstruct [
    sequence_name: nil,
    sequence: nil,
    return_to_editor: false,
    next_scenes: nil,
    waiting_for_click: false,
    last_forced_events: nil,
    force_event: nil,
  ]
  alias __MODULE__
  alias RiichiAdvanced.GameState.Debug
  alias RiichiAdvanced.ModLoader
  require Logger

  def setup_tutorial(nil), do: nil
  def setup_tutorial(sequence_name) do
    # read the tutorial file
    # return_to_editor just means we must have loaded it from the editor (the tutorial _file_ doesn't exist)
    # this only changes the back button to go back to the editor instead
    {sequence_json, return_to_editor} = 
      case File.read(Application.app_dir(:riichi_advanced, "/priv/static/tutorials/#{sequence_name}.json")) do
        {:ok, sequence_json} -> {sequence_json, false}
        {:error, _err}       ->
          # try loading custom ruleset from cache
          {:ok, sequence_json} = RiichiAdvanced.Cache.get({:cache_sequences, sequence_name}, "{}")
          {sequence_json, true}
      end

    # decode the sequence json
    sequence = try do
      case Jason.decode(ModLoader.strip_comments(sequence_json)) do
        {:ok, sequence} -> sequence
        {:error, err} ->
          Logger.error("Erroring json:")
          Logger.error(inspect(sequence_json))
          Logger.error("WARNING: Failed to read sequence file at character position #{err.position}!\nRemember that trailing commas are invalid!")
          %{}
      end
    rescue
      ArgumentError -> 
        IO.puts("WARNING: Sequence \"#{sequence_name}\" doesn't exist!")
        %{}
    end

    update_tutorial(Map.get(sequence["scenes"], "start", []))

    %Tutorial{
      sequence: sequence,
      sequence_name: sequence_name,
      return_to_editor: return_to_editor,
    }
  end

  def trigger_next_scene(state, choice) do
    state.force_event.([], true) # first block events
    next_scene = if is_integer(choice) do Enum.at(state.next_scenes, choice) else choice end
    if next_scene != :resume do
      Map.get(state.sequence["scenes"], next_scene, [])
    else :resume end
    |> update_tutorial()
    state = put_in(state.next_scenes, nil)
    state
  end

  def await_click(state, next_scene) do
    state = put_in(state.next_scenes, [next_scene])
    state = put_in(state.waiting_for_click, true)
    state
  end

  def handle_click(state) when not state.waiting_for_click, do: state
  def handle_click(state) do
    if Debug.debug_tutorial() do IO.puts("\nresuming tutorial actions due to click\n") end
    put_in(state.waiting_for_click, false)
    |> RiichiAdvancedWeb.GameLive.Tutorial.trigger_next_scene(0)
  end

  def force_event(state, next_scenes, events, blocking?) do
    state.force_event.(events, blocking?)
    if Debug.debug_tutorial() do IO.puts("#{if blocking? do "Forcing" else "Awaiting" end} events #{inspect(events)}") end
    state = put_in(state.next_scenes, next_scenes)
    state = put_in(state.last_forced_events, events)
    state
  end

  def receive_update(state, last_event) do
    if state.next_scenes != nil and not state.waiting_for_click and last_event in state.last_forced_events do
      if Debug.debug_tutorial() do
        IO.puts("\nresuming tutorial actions due to forced_events == [] and last event == #{inspect(last_event)}\n")
      end
      i = Enum.find_index(state.last_forced_events, & &1 == last_event)
      Tutorial.trigger_next_scene(state, i)
    else state end
  end

  defp update_tutorial(actions) do
    Phoenix.LiveView.send_update(RiichiAdvancedWeb.TutorialOverlayComponent, id: "tutorial-overlay", actions: actions)
  end
end

defmodule RiichiAdvancedWeb.GameLive do
  alias RiichiAdvanced.GameState
  alias RiichiAdvanced.GameState.Debug
  alias RiichiAdvanced.GameState.Game
  alias RiichiAdvanced.GameState.Marking
  alias RiichiAdvanced.GameState.Rules
  alias RiichiAdvanced.ModLoader
  alias RiichiAdvanced.ModLoader.ModState
  alias RiichiAdvanced.Utils
  alias RiichiAdvancedWeb.GameLive.InteractionState
  alias RiichiAdvancedWeb.GameLive.Tutorial
  use Gettext, backend: RiichiAdvancedWeb.Gettext
  use RiichiAdvancedWeb, :live_view
  import RiichiAdvancedWeb.GameComponents

  @riichi_buttons ~w(riichi open_riichi)

  def mount(params, session, socket) do
    socket = socket
    |> assign(:session_id, session["session_id"])
    |> assign(:room_code, params["room_code"])
    |> assign(:ruleset, params["ruleset"])
    |> assign(:nickname, Map.get(params, "nickname", ""))
    |> assign(:seat_param, params["seat"])
    |> assign(:lang, Map.get(params, "lang", "en"))
    |> assign(:game_state, nil)
    |> assign(:messages, [])
    |> assign(:messages_state, nil)
    |> assign(:state, %Game{})
    |> assign(:seat, :east)
    |> assign(:shimocha, :south)
    |> assign(:toimen, :west)
    |> assign(:kamicha, :north)
    |> assign(:viewer, :spectator)
    |> assign(:display_riichi_sticks, false)
    |> assign(:display_honba, false)
    |> assign(:loading, true)
    |> assign(:marking, false)
    |> assign(:revealed_tiles, nil)
    |> assign(:waiting_on_timer, false)
    |> assign(:prev_timer, 0)
    |> assign(:tutorial_state, nil)
    |> assign(:interaction_state, %InteractionState{})
    |> assign(:wait_configuration, nil)
    |> assign(:wait_assist_enabled, true)
    |> assign(:wait_request, nil)
    |> assign(:wait_preview, nil)
    |> assign(:discard_candidate_request, nil)

    # liveviews mount twice; we only want to init a new player on the second mount
    # also do not init anything if the node is currently draining for cutover
    if connected?(socket) and not :persistent_term.get(:drain, false) do
      # check if we're a tutorial; if so, load its mods/config instead
      socket = assign(socket, :tutorial_state, Tutorial.setup_tutorial(params["sequence"]))
      socket = if socket.assigns.tutorial_state != nil do
        assign(socket, :room_code, Ecto.UUID.generate())
      else socket end
      {mods, config} = case socket.assigns.tutorial_state do
        nil ->
          # not a tutorial, load mods/config as normal
          {:ok, last_mods} = RiichiAdvanced.Cache.get({:cache_mods, socket.assigns.ruleset, socket.assigns.room_code}, [])
          {:ok, last_config} = RiichiAdvanced.Cache.get({:cache_configs, socket.assigns.ruleset, socket.assigns.room_code}, nil)
          {last_mods, last_config}
        %{sequence: sequence} ->
          # first load default mods
          {:ok, rules_ref} = ModState.load_ruleset(socket.assigns.ruleset)
          |> ModState.extract_json()
          |> Rules.load_rules(socket.assigns.ruleset)
          default_mods = Rules.get(rules_ref, "default_mods", [])
          # then add or remove mods as specified in the tutorial sequence
          added_mods = Map.get(sequence, "mods", [])
          removed_mods = Map.get(sequence, "removed_mods", [])
          |> MapSet.new(fn
            %{"name" => name} -> name
            name -> name
          end)
          mods = Enum.reject(default_mods ++ added_mods, fn
            %{"name" => name} -> name in removed_mods
            name -> name in removed_mods
          end)
          |> Enum.map(&case &1 do
            %{"name" => name, "config" => config} -> %{name: name, config: config}
            mod -> mod
          end)
          config = Map.get(sequence, "config", {})
          {mods, config}
      end
      config = if is_map(config) do Jason.encode!(config) else config end

      # subscribe to state updates
      # make sure to do this before starting a game process!
      Phoenix.PubSub.subscribe(RiichiAdvanced.PubSub, socket.assigns.ruleset <> ":" <> socket.assigns.room_code)

      # start a new game process, if it doesn't exist already
      init_actions = [
        ["init_player", socket.assigns.session_id, socket.assigns.seat_param],
        ["fetch_messages", socket.assigns.session_id],
        ["initialize_game"]
      ]
      init_actions = if socket.assigns.tutorial_state != nil do
        [["initialize_tutorial"] | init_actions] # block events if we're a tutorial
      else init_actions end
      args = [room_code: socket.assigns.room_code, ruleset: socket.assigns.ruleset, mods: mods, config: config, init_actions: init_actions, name: Utils.via_registry("game", socket.assigns.ruleset, socket.assigns.room_code)]
      game_spec = Supervisor.child_spec(%{
        id: {RiichiAdvanced.GameSupervisor, socket.assigns.ruleset, socket.assigns.room_code},
        start: {RiichiAdvanced.GameSupervisor, :start_link, [args]}
      }, restart: :temporary)
      case DynamicSupervisor.start_child(RiichiAdvanced.GameSessionSupervisor, game_spec) do
        {:ok, _pid} ->
          IO.puts("Starting game session #{socket.assigns.room_code}")
        {:error, {:shutdown, error}} ->
          IO.puts("Error when starting game session #{socket.assigns.room_code}")
          IO.inspect(error)
        {:error, {:already_started, _pid}} ->
          [{game_state, _}] = Utils.registry_lookup("game_state", socket.assigns.ruleset, socket.assigns.room_code)
          IO.puts("Already started game session #{socket.assigns.room_code} #{inspect(game_state)}")
          GenServer.cast(game_state, {:init_player, socket.assigns.session_id, socket.assigns.seat_param})
          GenServer.cast(game_state, {:fetch_messages, socket.assigns.session_id})
      end

      {:ok, socket}
    else
      {:ok, socket}
    end
  end

  def update_tutorial_state(socket, f) do
    assign(socket, :tutorial_state, f.(socket.assigns.tutorial_state))
  end

  def update_interaction_state(socket, f) do
    assign(socket, :interaction_state, f.(socket.assigns.interaction_state))
  end

  def render(assigns) do
    wait_panel = case {assigns.wait_request, assigns.wait_preview} do
      {%{id: id, source: source, snapshot: %{index: index}, score: score}, waits}
          when (is_list(waits) and waits != []) or (is_nil(waits) and not is_nil(score)) ->
        waits = waits || []
        score = if score, do: Map.put(score, :count,
          Enum.find_value(waits, fn {tile, count, _} -> if tile == score.tile, do: count end))
        %{kind: :waits, source: source, index: index, waits: waits, request_id: id,
          details?: source in [:selected, :current] and felt_player?(assigns.viewer, assigns.seat, assigns.tutorial_state),
          score: score}
      {%{source: source, snapshot: %{index: index}}, {:effective_draws, [_ | _] = draws}} ->
        %{kind: :effective_draws, source: source, index: index, waits: draws}
      _ -> nil
    end
    candidates = if assigns.discard_candidate_request, do: assigns.discard_candidate_request.hints, else: %{}
    assigns = assign(assigns, riichi_phase: riichi_phase(assigns.state, assigns.seat), wait_panel: wait_panel, discard_hints: candidates)

    ~H"""
    <.game_view
      state={@state}
      ruleset={@ruleset}
      seat={@seat}
      game_state={@game_state}
      viewer={@viewer}
      lang={@lang}
      display_riichi_sticks={@display_riichi_sticks}
      display_honba={@display_honba}
      waiting_on_timer={@waiting_on_timer}
      marking={@marking}
      revealed_tiles={@revealed_tiles}
      loading={@loading}
      tutorial_state={@tutorial_state}
      interaction_state={@interaction_state}
      riichi_cut={not is_nil(@interaction_state.pending_riichi_button) or not is_nil(@riichi_phase)}
      riichi_marking={@viewer == @seat and @riichi_phase == :riichi_mark}
      wait_preview={@wait_panel}
      discard_hints={@discard_hints}
      wait_assist={if @viewer == @seat and @wait_configuration, do: @wait_assist_enabled}
      messages={@messages}
      messages_state={@messages_state}
      mobile_layout={felt_player?(@viewer, @seat, @tutorial_state)}
    >
    </.game_view>
    """
  end

  defp felt_player?(viewer, seat, tutorial), do: viewer == seat and viewer != :spectator and is_nil(tutorial)

  defp riichi_phase(%{game_active: true, turn: seat, awaiting_discard: true} = state, seat) do
    status = state.players[seat].status
    cond do
      "riichi" not in status or "just_reached" not in status -> nil
      cancellable_riichi_mark?(state, seat) -> :riichi_mark
      true -> :discard
    end
  end

  defp riichi_phase(_state, _seat), do: nil

  defp cancellable_riichi_mark?(state, seat) do
    marking = Map.get(state.marking, seat, [])
    targets = Keyword.drop(marking, Marking.special_keys())

    not Keyword.get(marking, :needs_confirm, false) and
      match?([hand: %{needed: 1, marked: [], restrictions: ["self", "can_discard"]}], targets) and
      Enum.any?(Rules.get(state.rules_ref, "enabled_mods", []), &(ModLoader.get_mod_name(&1) == "cancellable_riichi"))
  end

  defp pending_riichi_button(%{game_active: true, turn: seat, awaiting_discard: true} = state, seat, name)
       when name in @riichi_buttons do
    player = state.players[seat]

    # A queued cache update may still advertise the button before its actions run.
    if is_nil(riichi_phase(state, seat)) and (name in player.buttons or match?(%{name: ^name}, player.choice)),
      do: name
  end

  defp pending_riichi_button(_state, _seat, _name), do: nil

  def skip_or_discard_draw(socket) do
    if socket.assigns.interaction_state.selected_index == nil do
      # do a clientside can_discard check here
      if RiichiAdvanced.GameState.Actions.can_discard(socket.assigns.state, socket.assigns.seat, true) do
        # if draw, discard it
        # otherwise, if buttons, skip
        player = socket.assigns.state.players[socket.assigns.seat]
        if socket.assigns.seat == socket.assigns.state.turn and not Enum.empty?(player.draw) do
          play_tile(socket, length(player.hand), true)
        else
          if "skip" in player.buttons do
            GenServer.cast(socket.assigns.game_state, {:press_button, socket.assigns.seat, "skip"})
          end
          socket
        end
      else socket end
    else
      clear_tile_selection(socket)
    end
  end

  defp tile_input_ready?(interaction) do
    is_nil(interaction.preplayed_index) and is_nil(interaction.pending_riichi_button)
  end

  defp wait_snapshot(%{assigns: assigns}, seat, index) do
    phase = cond do
      not is_nil(index) -> riichi_phase(assigns.state, seat) || :discard
      seat == assigns.viewer -> :current
      true -> :public
    end

    if assigns.wait_assist_enabled and (phase == :public or tile_input_ready?(assigns.interaction_state)) do
      GameState.wait_snapshot(assigns.state, assigns.viewer, seat, index, assigns.wait_configuration, phase)
    end
  end

  defp clear_wait_preview(%{assigns: %{wait_request: nil}} = socket), do: socket

  defp clear_wait_preview(socket) do
    socket |> clear_wait_score() |> cancel_wait_queries() |> assign(wait_request: nil)
  end

  defp cancel_wait_queries(%{assigns: %{wait_request: nil}} = socket), do: socket

  defp cancel_wait_queries(%{assigns: %{wait_request: request}} = socket) do
    socket
    |> cancel_async({:wait_preview, request.id})
    |> cancel_async({:wait_labels, request.id})
    |> assign(:wait_preview, nil)
  end

  defp clear_wait_score(%{assigns: %{wait_request: %{score: %{id: id}} = request}} = socket) do
    socket
    |> cancel_async({:wait_score, id})
    |> assign(:wait_request, %{request | score: nil})
  end

  defp clear_wait_score(socket), do: socket

  defp clear_discard_candidates(%{assigns: %{discard_candidate_request: nil}} = socket), do: socket

  defp clear_discard_candidates(%{assigns: %{discard_candidate_request: request}} = socket) do
    socket |> cancel_async({:discard_candidates, request.id}) |> assign(:discard_candidate_request, nil)
  end

  defp refresh_discard_candidates(%{assigns: assigns} = socket) do
    snapshot =
      if assigns.viewer == assigns.seat and assigns.wait_assist_enabled and
           tile_input_ready?(assigns.interaction_state) do
        phase = riichi_phase(assigns.state, assigns.seat) || :discard
        GameState.discard_candidate_snapshot(assigns.state, assigns.seat, assigns.wait_configuration, phase)
      end

    case assigns.discard_candidate_request do
      _ when is_nil(snapshot) -> clear_discard_candidates(socket)
      %{snapshot: ^snapshot} -> socket
      _ ->
        id = make_ref()

        socket
        |> clear_discard_candidates()
        |> assign(:discard_candidate_request, %{id: id, snapshot: snapshot, hints: %{}})
        |> start_async({:discard_candidates, id}, fn -> GameState.discard_candidates(snapshot) end)
    end
  end

  defp clear_tile_selection(socket) do
    socket
    |> update_interaction_state(&%{&1 | selected_index: nil})
    |> clear_wait_preview()
  end

  defp select_tile(socket, index) do
    socket = update_interaction_state(socket, &%{&1 | selected_index: index})
    request_wait_preview(socket, wait_snapshot(socket, socket.assigns.seat, index), :selected)
  end

  defp submit_tile(socket, action, preplayed_index) do
    socket =
      socket
      |> clear_tile_selection()
      |> clear_discard_candidates()
      |> update_interaction_state(&%{&1 | preplayed_index: preplayed_index})

    GenServer.cast(socket.assigns.game_state, action)
    socket
  end

  defp request_current_waits(%{assigns: %{viewer: seat, seat: seat}} = socket) do
    request_wait_preview(socket, wait_snapshot(socket, seat, nil), :current)
  end

  defp request_current_waits(socket), do: clear_wait_preview(socket)

  defp request_wait_preview(socket, nil, :current), do: clear_wait_preview(socket)
  defp request_wait_preview(socket, nil, _source), do: request_current_waits(socket)

  defp request_wait_preview(socket, snapshot, source) do
    case socket.assigns.wait_request do
      %{snapshot: ^snapshot} = request ->
        assign(socket, :wait_request, %{request | source: source})

      previous ->
        id = System.unique_integer([:positive])
        # Discards can change the unseen count without changing the hand or its scoring context.
        score = case previous do
          %{source: ^source, snapshot: old, score: score} when not is_nil(score) ->
            fields = [:candidate, :labels, :score_mode]
            if Map.take(old, fields) == Map.take(snapshot, fields), do: score
          _ -> nil
        end
        socket = if score, do: socket, else: clear_wait_score(socket)

        socket
        |> cancel_wait_queries()
        |> assign(:wait_request, %{id: id, snapshot: snapshot, source: source, score: score})
        |> start_async({:wait_preview, id}, fn ->
          case GameState.get_visible_waits(snapshot) do
            [] -> {:effective_draws, GameState.get_visible_effective_draws(snapshot)}
            waits -> waits
          end
        end)
    end
  end

  defp refresh_wait_preview(%{assigns: %{wait_request: %{source: source} = request}} = socket)
       when source != :current do
    case wait_snapshot(socket, request.snapshot.seat, request.snapshot.index) do
      %{candidate: candidate} = snapshot when candidate == request.snapshot.candidate ->
        request_wait_preview(socket, snapshot, request.source)

      _ ->
        request_current_waits(socket)
    end
  end

  defp refresh_wait_preview(socket), do: request_current_waits(socket)

  defp play_tile(socket, index, force?) do
    %{state: state, seat: seat, interaction_state: interaction} = socket.assigns

    cond do
      not tile_input_ready?(interaction) ->
        socket

      not is_nil(riichi_phase(state, seat)) and not legal_riichi_cut?(state, seat, index) ->
        socket

      seat == state.turn and (force? or interaction.selected_index == index) ->
        preplayed_index = if is_nil(socket.assigns.tutorial_state), do: index
        submit_tile(socket, {:play_tile, seat, index}, preplayed_index)

      true ->
        select_tile(socket, index)
    end
  end

  defp legal_riichi_cut?(state, seat, index) when is_integer(index) and index >= 0 do
    player = state.players[seat]
    GameState.Actions.can_discard(state, seat) and
      GameState.is_playable?(state, seat, Enum.at(player.hand ++ player.draw, index))
  end

  defp legal_riichi_cut?(_state, _seat, _index), do: false

  defp changed_rack?(before, after_state, seat) do
    fields = [:hand, :draw, :calls]
    before.turn != after_state.turn or
      Map.take(Map.get(before.players, seat, %{}), fields) != Map.take(Map.get(after_state.players, seat, %{}), fields)
  end

  def handle_async({:discard_candidates, id}, {:ok, {kind, indices}}, socket) do
    case socket.assigns.discard_candidate_request do
      %{id: ^id} = request ->
        hints = Map.new(indices, &{&1, kind})
        {:noreply, assign(socket, :discard_candidate_request, %{request | hints: hints})}

      _ -> {:noreply, socket}
    end
  end

  def handle_async({:discard_candidates, _id}, _response, socket), do: {:noreply, socket}

  def handle_async({phase, id}, response, socket) when phase in [:wait_preview, :wait_labels] do
    case {socket.assigns.wait_request, response} do
      {%{id: ^id, snapshot: %{labels: labels} = snapshot}, {:ok, [_ | _] = waits}}
          when phase == :wait_preview and not is_nil(labels) ->
        {:noreply, socket |> assign(:wait_preview, waits)
         |> start_async({:wait_labels, id}, fn -> GameState.get_visible_wait_labels(snapshot, waits) end)}

      {%{id: ^id}, {:ok, waits}} ->
        {:noreply, assign(socket, :wait_preview, waits)}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_async({:wait_score, id}, response, socket) do
    case socket.assigns.wait_request do
      %{score: %{id: ^id}} ->
        result = case response do
          {:ok, value} -> value
          {:exit, _} -> :unknown
        end
        {:noreply, update(socket, :wait_request, &put_in(&1.score.result, result))}

      _ -> {:noreply, socket}
    end
  end

  defp navigate_back(socket) do
    cond do
      socket.assigns.tutorial_state == nil -> push_navigate(socket, to: ~p"/room/#{socket.assigns.ruleset}/#{socket.assigns.room_code}?nickname=#{socket.assigns.nickname}&lang=#{socket.assigns.lang}&seat=#{socket.assigns.seat}")
      socket.assigns.tutorial_state.return_to_editor -> push_navigate(socket, to: ~p"/tutorial_creator?ruleset=#{socket.assigns.ruleset}&seat=#{socket.assigns.seat_param}&tutorial_id=#{socket.assigns.tutorial_state.sequence_name}&nickname=#{socket.assigns.nickname}&lang=#{socket.assigns.lang}")
      true -> push_navigate(socket, to: ~p"/tutorial/#{socket.assigns.ruleset}?nickname=#{socket.assigns.nickname}&lang=#{socket.assigns.lang}")
    end
  end

  def handle_event("noop", _assigns, socket), do: {:noreply, socket}
  def handle_event("back", _assigns, socket), do: {:noreply, navigate_back(socket)}

  def handle_event("cancel_wait_selection", _params, socket) do
    {:noreply, socket |> update_interaction_state(&%{&1 | selected_index: nil}) |> request_current_waits()}
  end

  def handle_event("toggle_wait_assist", _params, socket) do
    socket = socket |> clear_tile_selection() |> assign(:wait_assist_enabled, not socket.assigns.wait_assist_enabled)
    {:noreply, socket |> request_current_waits() |> refresh_discard_candidates()}
  end

  def handle_event("preview_win_score", %{"request" => request_id, "index" => raw_index}, socket)
      when is_binary(raw_index) do
    with %{viewer: seat, seat: seat, tutorial_state: nil, wait_assist_enabled: true,
           wait_request: %{id: id, source: source, snapshot: snapshot} = request,
           wait_preview: [_ | _] = waits} <- socket.assigns,
         true <- source in [:selected, :current] and request_id == to_string(id),
         {index, ""} when index >= 0 <- Integer.parse(raw_index),
         {tile, _, _} <- Enum.at(waits, index) do
      socket = clear_wait_score(socket)
      if match?(%{tile: ^tile}, request.score) do
        {:noreply, socket}
      else
        score = %{id: make_ref(), tile: tile, result: nil}
        {:noreply, socket
         |> assign(:wait_request, %{request | score: score})
         |> start_async({:wait_score, score.id}, fn -> GameState.get_visible_wait_score(snapshot, tile) end)}
      end
    else
      _ -> {:noreply, socket}
    end
  end

  def handle_event("close_wait_score", _params, socket), do: {:noreply, clear_wait_score(socket)}

  def handle_event("play_tile", %{"index" => raw_index}, %{assigns: %{viewer: seat, seat: seat}} = socket)
      when is_binary(raw_index) and seat != :spectator do
    # Process taps in LiveView so an earlier tap cannot be queued behind a later settings change.
    case Integer.parse(raw_index) do
      {index, ""} when index >= 0 -> {:noreply, play_tile(socket, index, false)}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("select_riichi_tile", %{"index" => raw_index}, %{assigns: %{viewer: seat, seat: seat}} = socket)
      when is_binary(raw_index) and seat != :spectator do
    %{state: state, interaction_state: interaction} = socket.assigns

    with {index, ""} when index >= 0 <- Integer.parse(raw_index),
         true <- tile_input_ready?(interaction),
         :riichi_mark <- riichi_phase(state, seat),
         true <- Marking.can_mark_discard?(state, seat, index) do
      if interaction.selected_index == index do
        {:noreply, submit_tile(socket, {:mark_tile, seat, seat, index, :hand}, index)}
      else
        {:noreply, select_tile(socket, index)}
      end
    else
      _ -> {:noreply, socket}
    end
  end

  def handle_event("play_dragged_tile", %{"index" => index}, %{assigns: %{state: state, viewer: seat, seat: seat}} = socket)
      when seat != :spectator and is_integer(index) and index >= 0 do
    # Felt touch drags go to this view. Mouse drags still use the hand component.
    socket = if is_nil(riichi_phase(state, seat)), do: play_tile(socket, index, true), else: clear_tile_selection(socket)
    {:noreply, socket}
  end

  def handle_event("log", _assigns, socket) do
    log = GenServer.call(socket.assigns.game_state, :get_log)
    socket = push_event(socket, "copy-log", %{log: log})
    {:noreply, socket}
  end

  def handle_event(event, %{"classes" => classes}, socket) when event in ["double_clicked", "right_clicked"] do
    socket = if "tile" not in classes and is_nil(socket.assigns.tutorial_state),
      do: skip_or_discard_draw(socket), else: socket
    {:noreply, socket}
  end

  def handle_event("button_clicked", %{"name" => name}, socket) do
    %{state: state, seat: seat} = socket.assigns
    pending = socket.assigns.interaction_state.pending_riichi_button || pending_riichi_button(state, seat, name)
    socket = if name in @riichi_buttons, do: clear_tile_selection(socket), else: clear_wait_preview(socket)
    socket = update_interaction_state(socket, &%{&1 | hovered_called_tile: nil, hovered_call_choice: nil, pending_riichi_button: pending})
    socket = if pending, do: clear_discard_candidates(socket), else: socket
    socket = if socket.assigns.tutorial_state == nil do
      update_interaction_state(socket, &%{&1 | hide_buttons: true})
    else socket end
    GenServer.cast(socket.assigns.game_state, {:press_button, seat, name})
    {:noreply, socket}
  end

  def handle_event("auto_button_toggled", %{"name" => name, "enabled" => enabled}, socket) do
    if socket.assigns.tutorial_state == nil do
      enabled = enabled == "true"
      GenServer.cast(socket.assigns.game_state, {:toggle_auto_button, socket.assigns.seat, name, not enabled})
    end
    {:noreply, socket}
  end

  def handle_event("call_button_clicked", %{"tile" => called_tile, "choice" => choice}, socket) do
    call_choice = Enum.map(String.split(choice, ","), &Utils.to_tile/1)
    GenServer.cast(socket.assigns.game_state, {:press_call_button, socket.assigns.seat, call_choice, Utils.to_tile(called_tile)})
    {:noreply, socket}
  end

  def handle_event("call_button_clicked", %{"choice" => choice}, socket) do
    call_choice = Enum.map(String.split(choice, ","), &Utils.to_tile/1)
    GenServer.cast(socket.assigns.game_state, {:press_call_button, socket.assigns.seat, call_choice, nil})
    {:noreply, socket}
  end

  def handle_event("saki_card_clicked", %{"choice" => choice}, socket) do
    GenServer.cast(socket.assigns.game_state, {:press_saki_card, socket.assigns.seat, choice})
    {:noreply, socket}
  end

  def handle_event("cancel_call_buttons", _assigns, socket) do
    GenServer.cast(socket.assigns.game_state, {:cancel_call_buttons, socket.assigns.seat})
    {:noreply, socket}
  end

  def handle_event("confirm_marked_objects", _assigns, socket) do
    GenServer.cast(socket.assigns.game_state, {:confirm_marked_objects, socket.assigns.seat})
    {:noreply, socket}
  end

  def handle_event("clear_marked_objects", _assigns, socket) do
    GenServer.cast(socket.assigns.game_state, {:clear_marked_objects, socket.assigns.seat})
    {:noreply, socket}
  end

  def handle_event("cancel_marked_objects", _assigns, socket) do
    %{state: state, seat: seat} = socket.assigns
    socket = if riichi_phase(state, seat) == :riichi_mark, do: clear_tile_selection(socket), else: socket
    GenServer.cast(socket.assigns.game_state, {:reset_marking, seat})
    {:noreply, socket}
  end

  def handle_event("ready_for_next_round", _assigns, socket) do
    if socket.assigns.seat != :spectator do
      GenServer.cast(socket.assigns.game_state, {:ready_for_next_round, socket.assigns.seat})
    end
    socket = assign(socket, :waiting_on_timer, true)
    socket = assign(socket, :prev_timer, socket.assigns.state.timer)
    {:noreply, socket}
  end

  def handle_event("toggle_next_dealer", _assigns, socket) do
    status = socket.assigns.state.players[socket.assigns.seat].status
    GenServer.cast(socket.assigns.game_state, {:toggle_next_dealer, socket.assigns.seat, "renchan" in status})
    {:noreply, socket}
  end

  def handle_event("hover_button", %{"name" => name}, socket) do
    player = socket.assigns.state.players[socket.assigns.viewer]
    {called_tile, call_choice} = case Map.get(player.button_choices, name, nil) do
      {:call, choices} ->
        if choices != nil do
          choices = choices
          |> Enum.filter(fn {_called_tile, call_choice} -> not Enum.empty?(call_choice) end)
          case choices do
            [{called_tile, [call_choice]}] -> {called_tile, call_choice}
            _                              -> {nil, nil}
          end
        else {nil, nil} end
      _ -> {nil, nil}
    end
    socket = update_interaction_state(socket, &%{&1 | hovered_called_tile: called_tile})
    buttons = Rules.get(socket.assigns.state.rules_ref, "buttons", %{})
    is_upgrade = get_in(buttons[name]["upgrades"]) != nil
    socket = update_interaction_state(socket, &%{&1 | hovered_call_choice: if is_upgrade do nil else call_choice end})
    {:noreply, socket}
  end

  def handle_event("hover_off_button", _assigns, socket) do
    socket = update_interaction_state(socket, &%{&1 | hovered_called_tile: nil, hovered_call_choice: nil})
    {:noreply, socket}
  end

  def handle_event("hover_hand", %{"seat" => direction}, socket) do
    seat = Enum.find(socket.assigns.state.available_seats, &(Atom.to_string(&1) == direction))
    socket = update_interaction_state(socket, &%{&1 | hovered_hand: seat})
    socket = if seat == socket.assigns.viewer or match?(%{source: :selected}, socket.assigns.wait_request), do: socket,
      else: request_wait_preview(socket, wait_snapshot(socket, seat, nil), :public)
    {:noreply, socket}
  end

  def handle_event("hover_off_hand", _assigns, socket) do
    socket = update_interaction_state(socket, &%{&1 | hovered_hand: nil})
    socket = if match?(%{source: :public}, socket.assigns.wait_request), do: request_current_waits(socket), else: socket
    {:noreply, socket}
  end

  def handle_event("declare_dead_hand", %{"seat" => seat}, socket) do
    if socket.assigns.seat == socket.assigns.state.turn do
      dead_seat = case seat do
        "east"  -> :east
        "south" -> :south
        "west"  -> :west
        "north" -> :north
      end
      GenServer.cast(socket.assigns.game_state, {:declare_dead_hand, socket.assigns.seat, dead_seat})
    end
    {:noreply, socket}
  end

  def handle_event("change_language", %{"lang" => lang}, socket) do
    if lang == socket.assigns.lang do
      {:noreply, socket}
    else
      {:noreply, socket |> clear_tile_selection() |> assign(:lang, lang) |> request_current_waits()}
    end
  end

  def handle_event("tutorial_overlay_clicked", _assigns, socket), do: {:noreply, update_tutorial_state(socket, &Tutorial.handle_click(&1))}

  def handle_event(_event, _assigns, socket) do
    {:noreply, socket}
  end

  def handle_info(:back, socket) do
    {:noreply, navigate_back(socket)}
  end

  def handle_info({:play_tile, index, force?}, socket), do: {:noreply, play_tile(socket, index, force?)}

  def handle_info({:mark_tile, seat, index, source}, socket) do
    %{state: state, viewer: viewer} = socket.assigns

    if source == :hand and viewer == seat and riichi_phase(state, seat) == :riichi_mark do
      # A riichi cut is submitted only by the tile confirmation handler.
      {:noreply, socket}
    else
      GenServer.cast(socket.assigns.game_state, {:mark_tile, viewer, seat, index, source})
      {:noreply, clear_tile_selection(socket)}
    end
  end

  def handle_info({:unmark_tile, seat, index, source}, socket) do
    GenServer.cast(socket.assigns.game_state, {:unmark_tile, socket.assigns.viewer, seat, index, source})
    {:noreply, clear_tile_selection(socket)}
  end

  def handle_info({:hover, index}, socket) do
    if match?(%{source: :selected}, socket.assigns.wait_request) do
      {:noreply, socket}
    else
      {:noreply, request_wait_preview(socket, wait_snapshot(socket, socket.assigns.seat, index), :hover)}
    end
  end

  def handle_info(:hover_off, socket) do
    socket =
      if match?(%{source: :hover}, socket.assigns.wait_request),
        do: request_current_waits(socket),
        else: socket

    {:noreply, socket}
  end

  def handle_info({:reindex_hand, from, to}, socket) do
    GenServer.cast(socket.assigns.game_state, {:reindex_hand, socket.assigns.seat, from, to})
    {:noreply, clear_tile_selection(socket)}
  end

  # tutorial stuff
  def handle_info({:play_scene, next_scene}, socket), do: {:noreply, update_tutorial_state(socket, &Tutorial.trigger_next_scene(&1, next_scene))}
  def handle_info({:await_click, next_scene}, socket), do: {:noreply, update_tutorial_state(socket, &Tutorial.await_click(&1, next_scene))}
  def handle_info({:force_event, next_scenes, events, blocking?}, socket), do: {:noreply, update_tutorial_state(socket, &Tutorial.force_event(&1, next_scenes, events, blocking?))}

  def handle_info(%{topic: topic, event: "initialize_player", payload: %{"session_id" => session_id, "game_state" => game_state, "state" => state, "seat" => seat, "spectator" => spectator}}, socket) do
    if topic == (socket.assigns.ruleset <> ":" <> socket.assigns.room_code) and session_id != nil and socket.assigns.session_id == session_id do
      # subscribe to this game state's exit monitor and init messages
      GenServer.call(game_state, {:link_player_socket, socket.assigns.session_id, seat, spectator, socket.assigns.nickname})

      socket = socket
      |> clear_wait_preview()
      |> assign(:game_state, game_state)
      |> assign(:state, state)
      |> assign(:seat, seat)
      |> assign(:viewer, if spectator do :spectator else seat end)
      |> assign(:wait_configuration, GameState.wait_configuration(state.rules_ref))
      |> assign(:display_riichi_sticks, Rules.get(state.rules_ref, "display_riichi_sticks", false))
      |> assign(:display_honba, Rules.get(state.rules_ref, "display_honba", false))
      |> assign(:marking, RiichiAdvanced.GameState.Marking.needs_marking?(state, seat))
      |> assign(:loading, false)
      |> request_current_waits()
      |> refresh_discard_candidates()

      # give tutorial a callback to force events
      socket = if socket.assigns.tutorial_state != nil do
        force_event = fn events, blocking? -> GenServer.call(game_state, {:force_event, events, blocking?}) end
        socket = assign(socket, :tutorial_state, %{ socket.assigns.tutorial_state | force_event: force_event })
        socket
      else socket end

      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  def handle_info(%{topic: topic, event: "fetch_messages", payload: %{"session_id" => session_id}}, socket) do
    if topic == (socket.assigns.ruleset <> ":" <> socket.assigns.room_code) and session_id != nil and socket.assigns.session_id == session_id do
      # fetch messages
      messages_init = RiichiAdvanced.MessagesState.link_player_socket(socket.root_pid, socket.assigns.session_id)
      socket = if Map.has_key?(messages_init, :messages_state) do
        socket = assign(socket, :messages_state, messages_init.messages_state)
        # subscribe to message updates
        Phoenix.PubSub.subscribe(RiichiAdvanced.PubSub, "messages:" <> socket.assigns.session_id)
        GenServer.cast(messages_init.messages_state, {:add_message, [
          cond do
            String.length(socket.assigns.room_code) < 20 and socket.assigns.state.mods != nil and not Enum.empty?(socket.assigns.state.mods) ->
              %{
                text: "Entered a %{ruleset} game (with %{mods} mods), room code %{room_code}",
                vars: %{
                  ruleset: {:text, socket.assigns.ruleset, %{bold: true}},
                  mods: {:text, Integer.to_string(length(socket.assigns.state.mods)), %{bold: true}},
                  room_code: {:text, socket.assigns.room_code, %{bold: true}},
                }
              }
            String.length(socket.assigns.room_code) < 20 ->
              %{
                text: "Entered a %{ruleset} game, room code %{room_code}",
                vars: %{
                  ruleset: {:text, socket.assigns.ruleset, %{bold: true}},
                  room_code: {:text, socket.assigns.room_code, %{bold: true}}
                }
              }
            socket.assigns.state.forced_events != nil ->
              %{
                text: "Viewing tutorial for %{ruleset}",
                vars: %{
                  ruleset: {:text, socket.assigns.ruleset, %{bold: true}},
                  room_code: {:text, socket.assigns.room_code, %{bold: true}}
                }
              }
            true ->
              %{
                text: "Viewing log for %{ruleset}",
                vars: %{
                  ruleset: {:text, socket.assigns.ruleset, %{bold: true}},
                  room_code: {:text, socket.assigns.room_code, %{bold: true}}
                }
              }
          end
        ]})
        socket
      else socket end
      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  def handle_info(%{topic: topic, event: "state_updated", payload: %{"state" => state}}, socket) do
    if topic == (socket.assigns.ruleset <> ":" <> socket.assigns.room_code) do
      # animate new calls
      num_calls_before = Map.new(socket.assigns.state.players, fn {seat, player} -> {seat, length(player.calls)} end)
      num_calls_after = Map.new(state.players, fn {seat, player} -> {seat, length(player.calls)} end)
      Enum.each(Map.keys(num_calls_before), fn seat ->
        if num_calls_after[seat] != nil and num_calls_after[seat] > num_calls_before[seat] do
          relative_seat = Utils.get_relative_seat(socket.assigns.seat, seat)
          send_update(RiichiAdvancedWeb.HandComponent, id: "hand #{relative_seat}", num_new_calls: num_calls_after[seat] - num_calls_before[seat])
        end
      end)

      # animate played tiles
      felt_hand? = felt_player?(socket.assigns.viewer, socket.assigns.seat, socket.assigns.tutorial_state)
      Enum.each(state.players, fn {seat, player} ->
        # The felt player's discard already animates via preplayed_index and the pond.
        # An invisible hand tile here could survive into the next draw.
        if player.last_discard != nil and not (felt_hand? and seat == socket.assigns.seat) do
          {tile, index} = player.last_discard
          relative_seat = Utils.get_relative_seat(socket.assigns.seat, seat)
          send_update(RiichiAdvancedWeb.HandComponent, id: "hand #{relative_seat}", hand: player.hand ++ player.draw, played_tile: tile, played_tile_index: index)
        end
      end)

      # get next tutorial scene
      socket = if state.forced_events != nil and Enum.empty?(state.forced_events) do
        update_tutorial_state(socket, &Tutorial.receive_update(&1, state.last_event))
      else socket end

      # reset waiting_on_timer to false if timer hits 0 or is higher than last timer
      socket = if state.timer == 0 or state.timer >= socket.assigns.prev_timer do
        assign(socket, :waiting_on_timer, false)
      else socket end

      %{state: previous, seat: seat, interaction_state: interaction} = socket.assigns
      pending = pending_riichi_button(state, seat, interaction.pending_riichi_button)
      riichi_phase_changed? = riichi_phase(previous, seat) != riichi_phase(state, seat)
      socket = if riichi_phase_changed? or (interaction.selected_index != nil and changed_rack?(previous, state, seat)) do
        clear_tile_selection(socket)
      else socket end

      socket = socket
      |> assign(:state, state)
      |> update_interaction_state(&%{&1 |
        playable_indices: state.players[seat].cache.playable_indices,
        preplayed_index: nil,
        pending_riichi_button: pending,
        hide_buttons: not is_nil(pending)
      })
      |> assign(:revealed_tiles, RiichiAdvanced.GameState.get_revealed_tiles(state))
      |> assign(:marking, RiichiAdvanced.GameState.Marking.needs_marking?(state, socket.assigns.seat))
      |> refresh_wait_preview()
      |> refresh_discard_candidates()
      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  def handle_info(%{topic: topic, event: "play_sound", payload: %{"seat" => seat, "path" => path}}, socket) do
    if topic == (socket.assigns.ruleset <> ":" <> socket.assigns.room_code) and (seat == nil or seat == socket.assigns.viewer) do
      socket = push_event(socket, "play-sound", %{path: path})
      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  def handle_info(%{topic: topic, event: "messages_updated", payload: %{"state" => state}}, socket) do
    if topic == "messages:" <> socket.assigns.session_id do
      socket = assign(socket, :messages, state.messages)
      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  def handle_info(%{topic: topic, event: "reset_visible_waits", payload: %{"seat" => seat}}, socket) do
    if topic == (socket.assigns.ruleset <> ":" <> socket.assigns.room_code) and socket.assigns.seat == seat do
      {:noreply, clear_wait_preview(socket)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:reset_hand_anim, seat}, socket) do
    relative_seat = Utils.get_relative_seat(socket.assigns.seat, seat)
    send_update(RiichiAdvancedWeb.HandComponent, id: "hand #{relative_seat}", hand: socket.assigns.state.players[seat].hand, played_tile: nil, played_tile_index: nil)
    {:noreply, socket}
  end

  def handle_info({:reset_call_anim, seat}, socket) do
    relative_seat = Utils.get_relative_seat(socket.assigns.seat, seat)
    send_update(RiichiAdvancedWeb.HandComponent, id: "hand #{relative_seat}", just_called: nil, just_upgraded: nil, just_called_flower: nil)
    {:noreply, socket}
  end

  def handle_info({:reset_draw_anim, seat}, socket) do
    relative_seat = Utils.get_relative_seat(socket.assigns.seat, seat)
    send_update(RiichiAdvancedWeb.HandComponent, id: "hand #{relative_seat}", just_drew: false, hand: socket.assigns.state.players[seat].hand, played_tile: nil, played_tile_index: nil)
    {:noreply, socket}
  end

  def handle_info(data, socket) do
    IO.puts("unhandled handle_info data:")
    IO.inspect(data)
    {:noreply, socket}
  end

end
