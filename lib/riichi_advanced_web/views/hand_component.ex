defmodule RiichiAdvancedWeb.HandComponent do
  alias RiichiAdvanced.GameState.Debug, as: Debug
  alias RiichiAdvanced.Riichi, as: Riichi
  alias RiichiAdvanced.Utils, as: Utils
  use RiichiAdvancedWeb, :live_component
  import RiichiAdvancedWeb.Translations

  def mount(socket) do
    socket = assign(socket, :lang, "en")
    socket = assign(socket, :your_hand?, false)
    socket = assign(socket, :revealed?, false)
    socket = assign(socket, :hover_index, nil)
    socket = assign(socket, :played_tile, nil)
    socket = assign(socket, :played_tile_index, nil)
    socket = assign(socket, :just_called, nil)
    socket = assign(socket, :just_upgraded, nil)
    socket = assign(socket, :just_called_flower, nil)
    socket = assign(socket, :just_drew, false)
    socket = assign(socket, :called_tile, nil)
    socket = assign(socket, :call_choice, nil)
    socket = assign(socket, :playable_indices, [])
    socket = assign(socket, :discard_hints, %{})
    socket = assign(socket, :preplayed_index, nil)
    socket = assign(socket, :status, [])
    socket = assign(socket, :calls, [])
    socket = assign(socket, :extraction_calls, [])
    socket = assign(socket, :felt_layout?, false)
    socket = assign(socket, :response_target, nil)
    socket = assign(socket, :aside, [])
    socket = assign(socket, :draw, [])
    socket = assign(socket, :marking, %{})
    socket = assign(socket, :riichi_marking, false)
    socket = assign(socket, :dead_hand_buttons, false)
    socket = assign(socket, :reserve_draw_slot?, false)
    {:ok, socket}
  end

  def render(assigns) do
    ~H"""
    <div class={[@id, @just_called != nil && "just-called", @just_upgraded != nil && "just-upgraded", @just_called_flower != nil && "just-called-flower", @just_drew && "just-drew", not Enum.empty?(@marking) && "marking"]} data-reserve-draw={@reserve_draw_slot?}>
      <%= if @your_hand? do %>
        <div class="tiles" phx-hook="SortableHand" id={@id <> " tiles"}>
          <% marking = not Enum.empty?(@marking) and @viewer != :spectator %>
          <% hand = for {i, tile, removed, highlight} <- prepare_hand(assigns), do: {i, tile, removed, [not marking && highlight && "highlight"]} %>
          <% draw = for {tile, i} <- prepare_draw(assigns), do: {i, tile, false, ["draw"]} %>
          <%= for {i, tile, removed, classes} <- hand ++ draw do %>
            <%= cond do %>
              <% removed -> %>
                <div class={["tile", Utils.strip_attrs(tile), "removed"]} data-id={i}><%= raw debug_tile(tile) %></div>
              <% not marking -> %>
                <% playable = not @your_turn? or i in @playable_indices %>
                <div class={Utils.get_tile_class(tile, i, assigns, [not playable && "inactive" | classes], true)}
                  data-id={i} phx-cancellable-click={if playable, do: "play_tile"} phx-value-index={if playable, do: i}
                  data-discard-hint={playable && @discard_hints[i]} data-response-target={@response_target == {:draw, i} && "draw"}
                ><%= raw debug_tile(tile) %></div>
              <% GenServer.call(@game_state, {:can_mark?, @viewer, @seat, i, :hand}) -> %>
                <div class={Utils.get_tile_class(tile, i, assigns, classes ++ ["markable"])}
                  data-id={i} phx-cancellable-click={if @riichi_marking, do: "select_riichi_tile", else: "mark_tile"}
                  phx-target={unless @riichi_marking, do: @myself} phx-value-index={i}
                  data-discard-hint={@riichi_marking && @discard_hints[i]}
                ><%= raw debug_tile(tile) %></div>
              <% GenServer.call(@game_state, {:is_marked?, @viewer, @seat, i, :hand}) -> %>
                <div class={Utils.get_tile_class(tile, i, assigns, classes ++ ["marked", "selected"])} phx-cancellable-click="unmark_tile" phx-target={@myself} phx-value-index={i} data-id={i}><%= raw debug_tile(tile) %></div>
              <% true -> %>
                <div class={Utils.get_tile_class(tile, i, assigns, classes ++ ["inactive"])} data-id={i}><%= raw debug_tile(tile) %></div>
            <% end %>
          <% end %>
        </div>
      <% else %>
        <div class="tiles" id={unless @revealed?, do: @id <> " tiles inactive"}
          phx-hover={if @revealed?, do: "hover_hand"} phx-hover-off={if @revealed?, do: "hover_off_hand"}
          phx-value-seat={if @revealed?, do: @seat}>
          <%= for {i, tile, removed, highlight} <- prepare_hand(assigns) do %>
            <div class={Utils.get_tile_class(tile, i, assigns, [removed && "removed", highlight && "highlight"], true)} data-id={i}><%= raw debug_tile(tile) %></div>
          <% end %>
          <%= for {tile, i} <- prepare_draw(assigns) do %>
            <div class={Utils.get_tile_class(tile, i, assigns, ["draw"], true)} data-id={i}><%= raw debug_tile(tile) %></div>
          <% end %>
        </div>
      <% end %>
      <div class="calls" id={@id <> " calls"}>
        <%= if not Enum.empty?(@marking) and @viewer != :spectator do %>
          <%= for {{_name, call}, i} <- prepare_calls(assigns) do %>
            <div class="dead-hand-button inactive" :if={@dead_hand_buttons and i == 0 and @seat != @viewer and @viewer != :spectator}></div>
            <%= cond do %>
              <% GenServer.call(@game_state, {:can_mark?, @viewer, @seat, i, :calls}) -> %>
                <div class="call" phx-cancellable-click="mark_call" phx-target={@myself} phx-value-index={i} data-id={i}>
                  <div class={Utils.get_tile_class(tile, i+100, assigns, ["markable"])} :for={tile <- call}><%= raw debug_tile(tile) %></div>
                </div>
              <% GenServer.call(@game_state, {:is_marked?, @viewer, @seat, i, :calls}) -> %>
                <div class="call" phx-cancellable-click="unmark_call" phx-target={@myself} phx-value-index={i} data-id={i}>
                  <div class={Utils.get_tile_class(tile, i+100, assigns, ["marked"])} :for={tile <- call}><%= raw debug_tile(tile) %></div>
                </div>
              <% true -> %>
                <div class="call" phx-target={@myself} phx-value-index={i} data-id={i}>
                  <div class={Utils.get_tile_class(tile, i+100, assigns)} :for={tile <- call}><%= raw debug_tile(tile) %></div>
                </div>
            <% end %>
          <% end %>
        <% else %>
          <%= for {{_name, call}, i} <- prepare_calls(assigns) do %>
            <div class={["dead-hand-button", (not @your_turn? || @dead_hand?) && "inactive"]} phx-cancellable-click="declare_dead_hand" phx-value-seat={@seat} :if={@dead_hand_buttons and i == 0 and @seat != @viewer and @viewer != :spectator}></div>
            <div class={["call", @just_called == i && "just-called", @just_upgraded == i && "just-upgraded"]} data-id={i} data-response-target={@response_target == {:meld_group, i} && "meld-group"}>
              <div class={Utils.get_tile_class(tile, i+100, assigns)} :for={{tile, position} <- Enum.with_index(call)} data-response-target={@response_target == {:meld, i, position} && "meld"}><%= raw debug_tile(tile) %></div>
            </div>
          <% end %>
        <% end %>
        <div class="call aside">
          <%= for {tile, i} <- prepare_aside(assigns) do %>
            <%= if not Enum.empty?(@marking) and @viewer != :spectator do %>
              <%= cond do %>
                <% GenServer.call(@game_state, {:can_mark?, @viewer, @seat, i, :aside}) -> %>
                  <div class={Utils.get_tile_class(tile, i, assigns, ["markable"])} phx-cancellable-click="mark_tile_aside" phx-target={@myself} phx-value-index={i} data-id={i}><%= raw debug_tile(tile) %></div>
                <% GenServer.call(@game_state, {:is_marked?, @viewer, @seat, i, :aside}) -> %>
                  <div class={Utils.get_tile_class(tile, i, assigns, ["marked"])} data-id={i}><%= raw debug_tile(tile) %></div>
                <% true -> %>
                  <div class={Utils.get_tile_class(tile, i, assigns)} data-id={i}><%= raw debug_tile(tile) %></div>
              <% end %>
            <% else %>
              <div class={Utils.get_tile_class(tile, i, assigns)} data-id={i}><%= raw debug_tile(tile) %></div>
            <% end %>
          <% end %>
        </div>
      </div>
      <div
        :for={{section, groups} <- exposed_tile_sections(assigns)}
        class={if section == "flowers", do: "calls flowers", else: section}
        id={@id <> " " <> section}
      >
        <div
          :for={{kind, tiles} <- groups}
          class="exposed-tiles-group"
          data-exposure={kind}
          title={exposure_label(@lang, kind)}
        >
          <span :if={@felt_layout? and kind in ["extraction", "other"]} class="exposed-tiles-marker" aria-label={exposure_label(@lang, kind)}>
            {if kind == "extraction", do: "抜", else: "+"}<small :if={length(tiles) > 1}>×{length(tiles)}</small>
          </span>
          <div class="exposed-tiles-pile">
            <div
              :for={{_, tile, i} <- tiles}
              class={Utils.get_tile_class(tile, i, assigns)}
              data-id={i}
              data-response-target={@response_target == {:exposure, i} && "exposure"}
              data-just-exposed={section == "north-exposures" and i == @just_called_flower}
            ><%= raw debug_tile(tile) %></div>
          </div>
        </div>
      </div>
    </div>
    """
  end


  def handle_event("play_dragged_tile", %{"index" => ix}, socket) do
    socket.assigns.force_play_tile.(ix)
    socket = assign(socket, :selected_index, nil)
    {:noreply, socket}
  end

  def handle_event("hover_tile", %{"index" => ix}, socket) do
    socket = assign(socket, :hover_index, ix)
    socket.assigns.hover.(ix)
    {:noreply, socket}
  end

  def handle_event("hover_off", _assigns, socket) do
    socket = assign(socket, :hover_index, nil)
    socket.assigns.hover_off.()
    {:noreply, socket}
  end

  def handle_event("reposition", %{"new" => to, "old" => from}, socket) do
    socket.assigns.reindex_hand.(from, to)
    {:noreply, socket}
  end

  def handle_event("mark_tile", %{"index" => index}, socket) do
    {ix, _} = Integer.parse(index)
    socket.assigns.mark_tile.(ix, :hand)
    {:noreply, socket}
  end

  def handle_event("unmark_tile", %{"index" => index}, socket) do
    {ix, _} = Integer.parse(index)
    socket.assigns.unmark_tile.(ix, :hand)
    {:noreply, socket}
  end

  def handle_event("mark_call", %{"index" => index}, socket) do
    {ix, _} = Integer.parse(index)
    socket.assigns.mark_tile.(ix, :calls)
    {:noreply, socket}
  end

  def handle_event("unmark_call", %{"index" => index}, socket) do
    {ix, _} = Integer.parse(index)
    socket.assigns.unmark_tile.(ix, :calls)
    {:noreply, socket}
  end

  def handle_event("mark_tile_aside", %{"index" => index}, socket) do
    {ix, _} = Integer.parse(index)
    socket.assigns.mark_tile.(ix, :aside)
    {:noreply, socket}
  end

  def hide_tiles(tiles, revealed?) do
    if revealed? do tiles else Enum.map(tiles, fn tile ->
      cond do
        Utils.strip_attrs(tile) == :"4x" -> :"4x"
        Utils.has_attr?(tile, ["revealed"]) -> tile
        true -> if Debug.debug_hands() do {:"1x", ["#{Utils.strip_attrs(tile)}" | Utils.get_attrs(tile)]} else :"1x" end
      end
    end) end
  end

  def sort_value_by_visibility({tile, i}, assigns) do
    visible = assigns.revealed? or Utils.has_attr?(tile, ["revealed"]) and Map.get(assigns, :played_tile_index, nil) != i
    if visible do i + 100 else i end
  end

  def prepare_hand(assigns) do
    # map tiles to [{index, tile, is_last_discard, is highlighted}]
    # even if we didn't use assigns, we need to pass in assigns so that marking changes will update these tiles
    highlighted_indices = if assigns.your_hand? and assigns.called_tile != nil do
      call_choice = if assigns.call_choice != nil do assigns.call_choice else [] end
      highlighted_tiles = if assigns.your_turn? do [assigns.called_tile] ++ call_choice else call_choice end
      {indices, _call_choice} = for {tile, i} <- Enum.with_index(assigns.hand), reduce: {[], highlighted_tiles} do
        {indices, tiles} ->
          case Enum.find_index(tiles, &Utils.same_tile(&1, tile)) do
            nil -> {indices, tiles}
            choice_ix -> {[i | indices], List.delete_at(tiles, choice_ix)}
          end
      end
      indices
    else [] end
    assigns.hand
    |> hide_tiles(assigns.revealed?)
    |> Enum.with_index()
    |> Enum.sort_by(&sort_value_by_visibility(&1, assigns))
    |> Enum.map(fn {tile, i} -> {
      if assigns.played_tile_index != nil and i >= assigns.played_tile_index do i-1 else i end,
      tile,
      i == assigns.played_tile_index,
      i in highlighted_indices
    } end)
  end

  def prepare_draw(assigns) do
    # map tiles to [{tile, index}]
    # even if we didn't use assigns, we need to pass in assigns so that marking changes will update these tiles
    hand_length = length(assigns.hand)
    assigns.draw
    |> hide_tiles(assigns.revealed?)
    |> Enum.with_index()
    |> Enum.map(fn {tile, ix} -> {tile, ix + hand_length} end)
    |> Enum.sort_by(&sort_value_by_visibility(&1, assigns))
  end

  def mark_last_sideways(call) do
    {call, _} = for tile <- Enum.reverse(call), reduce: {[], false} do
      {acc, true}  -> {[tile | acc], true}
      {acc, false} ->
        if Utils.has_attr?(tile, ["_sideways"]) do
          {[Utils.add_attr(tile, ["_last_sideways"]) | acc], true}
        else {[tile | acc], false} end
    end
    call
  end

  def prepare_calls(assigns) do
    # map calls to [{call, index}], omitting flowers
    # even if we didn't use assigns, we need to pass in assigns so that marking changes will update these tiles
    assigns.calls
    |> Enum.with_index()
    |> Enum.reject(fn {{name, _call}, _i} -> name in Riichi.flower_names() end)
    |> Enum.map(fn {{name, call}, i} -> {{name, mark_last_sideways(call)}, i} end)
  end

  def prepare_flowers(assigns) do
    # map calls to [{flower, index}]
    # even if we didn't use assigns, we need to pass in assigns so that marking changes will update these tiles
    assigns.calls
    |> Enum.with_index()
    |> Enum.filter(fn {{name, _call}, _i} -> name in Riichi.flower_names() end)
  end

  defp exposed_tile_sections(assigns) do
    groups = exposed_tile_groups(assigns)

    if assigns.felt_layout? do
      case List.keytake(groups, "north", 0) do
        {north, others} -> [{"flowers", others}, {"north-exposures", [north]}]
        nil -> [{"flowers", groups}]
      end
    else
      [{"flowers", groups}]
    end
  end

  def exposed_tile_groups(assigns) do
    tiles = assigns
    |> prepare_flowers()
    |> Enum.flat_map(fn {{name, tiles}, i} ->
      extraction? = name in ["pei", "nukidora"] or name in assigns.extraction_calls
      Enum.map(tiles, &{exposure_kind(name, extraction?, &1), &1, i})
    end)
    groups = Enum.group_by(tiles, &elem(&1, 0))
    for kind <- ["north", "flower", "extraction", "other"], group = groups[kind], do: {kind, group}
  end

  # Some rules store a bonus extraction as a "flower" call. Use its configured
  # action role before considering whether the extracted tile is a North wind.
  defp exposure_kind(name, extraction?, tile) do
    cond do
      extraction? and Utils.strip_attrs(tile) == :"4z" -> "north"
      name in ["flower", "start_flower"] and Riichi.is_flower?(tile) -> "flower"
      extraction? -> "extraction"
      true -> "other"
    end
  end

  defp exposure_label(lang, "north"), do: t(lang, "North extractions")
  defp exposure_label(lang, "flower"), do: t(lang, "Flowers")
  defp exposure_label(lang, "extraction"), do: t(lang, "Nukidora")
  defp exposure_label(lang, "other"), do: t(lang, "Exposed tiles")

  def prepare_aside(assigns) do
    # map tiles to [{tile, index}]
    # even if we didn't use assigns, we need to pass in assigns so that marking changes will update these tiles
    assigns.aside
    |> hide_tiles(assigns.revealed?)
    |> Enum.with_index()
    |> Enum.sort_by(&sort_value_by_visibility(&1, assigns))
  end

  # may be untrusted input, so we must validate
  @valid_tile_regex ~r/^[0-9]+[a-z]$/
  @valid_attr_regex ~r/^[a-zA-Z0-9_]+$/
  def debug_tile(tile) do
    if Debug.debug_hands() do
      attrs = Utils.get_attrs(tile)
      tile_id = Utils.strip_attrs(tile)
      if Regex.match?(@valid_tile_regex, Atom.to_string(tile_id)) and Enum.all?(attrs, &Regex.match?(@valid_attr_regex, &1)) do
        attr_string = Enum.map_join(attrs, &"<span>#{&1}</span>")
        "<span class=\"tile-debug\">#{tile_id}#{attr_string}</span>"
      else "" end
    else "" end
  end

  def update(assigns, socket) do
    # randomize position of played tile (if tedashi)
    no_played_tile_yet? = socket.assigns.played_tile_index == nil
    assigns = if not socket.assigns.revealed? and Map.has_key?(assigns, :played_tile_index) and assigns.played_tile_index != nil do
      not_visible = assigns.played_tile_index < length(socket.assigns.hand) and not Utils.has_attr?(Enum.at(socket.assigns.hand, assigns.played_tile_index), ["revealed"])
      if not_visible do
        if no_played_tile_yet? do
          Map.put(assigns, :played_tile_index, Enum.random(1..length(socket.assigns.hand)) - 1)
        else
          Map.put(assigns, :played_tile_index, socket.assigns.played_tile_index)
        end
      else assigns end
    else assigns end

    # animate incoming calls
    socket = if Map.has_key?(assigns, :calls) do
      changed_call_index = if length(socket.assigns.calls) < length(assigns.calls) do
        length(assigns.calls) - 1
      else
        Enum.zip(socket.assigns.calls, assigns.calls)
        |> Enum.find_index(fn {old, new} -> old != new end)
      end
      if changed_call_index != nil do
        {last_call_name, _last_call} = Enum.at(assigns.calls, -1)
        key = cond do
          last_call_name in Riichi.flower_names() -> :just_called_flower
          length(socket.assigns.calls) == length(assigns.calls) -> :just_upgraded
          true -> :just_called
        end
        socket = assign(socket, key, changed_call_index)
        send_update_after(__MODULE__, [id: assigns.id, just_called: nil, just_upgraded: nil, just_called_flower: nil], 750)
        socket
      else socket end
    else socket end

    # animate incoming draws
    socket = if Map.has_key?(assigns, :draw) and length(assigns.draw) > length(socket.assigns.draw) do
      socket = assign(socket, :just_drew, true)
      send_update_after(__MODULE__, [id: assigns.id, just_drew: false], 750)
      socket
    else socket end

    socket = assign(socket, Map.delete(assigns, :flash))

    # Only insert the animation placeholder into a fresh hand, never on a timer update.
    socket = if Map.has_key?(assigns, :hand) and socket.assigns.played_tile_index != nil do
      %{hand: hand, draw: draw, played_tile_index: index, played_tile: tile} = socket.assigns
      if assigns[:played_tile_index] != nil, do: Process.send_after(self(), {:reset_hand_anim, socket.assigns.seat}, 750)
      assign(socket, :hand, List.insert_at(hand ++ draw, index, tile))
    else socket end

    {:ok, socket}
  end
end
