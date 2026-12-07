defmodule RiichiAdvancedWeb.PondComponent do
  alias RiichiAdvanced.GameState.Debug
  alias RiichiAdvanced.Utils
  use RiichiAdvancedWeb, :live_component

  def mount(socket) do
    socket = assign(socket, :seat, nil)
    socket = assign(socket, :direction, nil)
    socket = assign(socket, :viewer, nil)
    socket = assign(socket, :pond, [])
    socket = assign(socket, :highlight?, false)
    socket = assign(socket, :just_discarded?, false)
    socket = assign(socket, :discard_animation, nil)
    socket = assign(socket, :seat_turn?, false)
    socket = assign(socket, :viewer_buttons?, false)
    socket = assign(socket, :riichi_index, nil)
    socket = assign(socket, :felt_layout, false)
    socket = assign(socket, :four_rows?, false)
    socket = assign(socket, :response_index, nil)
    socket = assign(socket, :marking, %{})
    {:ok, socket}
  end

  def render(assigns) do
    ~H"""
    <div class={["pond-region", @four_rows? && "four-rows"]} data-seat={@direction}>
      <%
        tiles = Enum.with_index(@pond, fn tile, index ->
          {tile, index, Utils.get_tile_class(tile, index, assigns)}
        end)
        {main_pond, continuation} = layout_discards(tiles, assigns)
      %>
      <div class={[@id, @highlight? and continuation == [] && "highlight"]}>
        <.discard_tiles entries={main_pond} pond={assigns} />
      </div>
      <div class={[@id, "secondary-pond", @highlight? && "highlight"]} :if={continuation != []}>
        <.discard_tiles entries={continuation} pond={assigns} />
      </div>
    </div>
    """
  end

  defp discard_tiles(assigns) do
    ~H"""
    <%= for {{tile, index, classes}, position} <- @entries do %>
      <% mark = marking_class(@pond, index) %>
      <% markable? = mark == "markable" %>
      <div
        class={classes ++ List.wrap(mark)}
        style={position}
        phx-cancellable-click={if markable?, do: "mark_tile"}
        phx-target={if markable?, do: @pond.myself}
        phx-value-index={if markable?, do: index}
        data-response-target={@pond.response_index == index && "discard"}
      ><%= raw debug_tile(tile) %></div>
    <% end %>
    """
  end

  defp layout_discards(tiles, %{felt_layout: false, four_rows?: four_rows?}) do
    tiles |> Enum.map(&{&1, nil}) |> Enum.split(if four_rows?, do: 24, else: length(tiles))
  end

  defp layout_discards(tiles, %{four_rows?: four_rows?, direction: direction}) do
    columns = if four_rows? or direction in [:kamicha, :shimocha], do: 6, else: 8
    extension = if four_rows?, do: 0, else: 2
    tail_columns = 3
    rows = div(24, columns)
    limit = 24 + extension
    {main, tail} = Enum.split(tiles, limit)

    main = position_discards(main, fn index ->
      if index < 24,
        do: {div(index, columns) + 1, rem(index, columns) + 1},
        else: {rows, columns + index - 23}
    end)

    tail = position_discards(tail, fn index ->
      slot = index - limit
      # Leave space for the two extended cells in the last primary row.
      slot = if slot >= (rows - 1) * tail_columns, do: slot + extension, else: slot
      {div(slot, tail_columns) + 1, rem(slot, tail_columns) + 1}
    end)

    {main, tail}
  end

  defp position_discards(tiles, slot) do
    {entries, _} = Enum.map_reduce(tiles, {nil, 0}, fn {_, index, classes} = tile, {previous_row, count} ->
      {row, col} = slot.(index)
      sideways_before = if row == previous_row, do: count, else: 0
      style = "--felt-discard-row: #{row}; --felt-discard-column: #{col}"
      style = if sideways_before == 0, do: style, else: style <> "; --felt-sideways-before: #{sideways_before}"

      count = if "sideways" in classes and "hidden" not in classes, do: sideways_before + 1, else: sideways_before
      {{tile, style}, {row, count}}
    end)

    entries
  end

  defp marking_class(pond, index) do
    cond do
      Enum.empty?(pond.marking) -> nil
      GenServer.call(pond.game_state, {:can_mark?, pond.viewer, pond.seat, index, :discard}) -> "markable"
      GenServer.call(pond.game_state, {:is_marked?, pond.viewer, pond.seat, index, :discard}) -> "marked"
      true -> nil
    end
  end

  def handle_event("mark_tile", %{"index" => index}, socket) do
    {ix, _} = Integer.parse(index)
    GenServer.cast(socket.assigns.game_state, {:mark_tile, socket.assigns.viewer, socket.assigns.seat, ix, :discard})
    {:noreply, socket}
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

  def update(%{reset_discard_animation: ref}, socket) do
    if socket.assigns.discard_animation == ref do
      {:ok, assign(socket, discard_animation: nil, just_discarded?: false, highlight?: false)}
    else
      {:ok, socket}
    end
  end

  def update(assigns, socket) do
    previous = socket.assigns

    socket = case assigns do
      %{riichi: true} when is_nil(previous.riichi_index) ->
        assign(socket, :riichi_index, length(previous.pond))

      %{riichi: false} -> assign(socket, :riichi_index, nil)
      _ -> socket
    end

    socket =
      socket
      |> assign(assigns)
      |> update_discard_animation(previous)

    current = socket.assigns
    highlight? = current.viewer != current.seat and current.seat_turn? and
      current.viewer_buttons? and current.just_discarded?

    {:ok, assign(socket, :highlight?, highlight?)}
  end

  defp update_discard_animation(socket, previous) do
    pond = socket.assigns.pond

    cond do
      pond == previous.pond ->
        socket

      previous.seat != nil and length(pond) == length(previous.pond) + 1 and
          List.starts_with?(pond, previous.pond) ->
        ref = make_ref()
        send_update_after(__MODULE__, [id: socket.assigns.id, reset_discard_animation: ref], 750)
        assign(socket, discard_animation: ref, just_discarded?: true)

      true ->
        assign(socket, discard_animation: nil, just_discarded?: false)
    end
  end
end
