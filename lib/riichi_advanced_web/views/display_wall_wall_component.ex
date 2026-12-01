defmodule RiichiAdvancedWeb.DisplayWallWallComponent do
  alias RiichiAdvanced.Utils, as: Utils
  use RiichiAdvancedWeb, :live_component

  def mount(socket) do
    socket = assign(socket, :wall, [])
    {:ok, socket}
  end

  def render(assigns) do
    levels = assigns.wall |> Enum.map(&length/1) |> Enum.max(fn -> 0 end)
    assigns = assign(assigns, :levels, max(1, levels))

    ~H"""
    <div class={@id} style={"--wall-stacks: #{max(1, length(@wall))}; --wall-levels: #{@levels}"}>
      <%= for tiles <- @wall do %>
          <%= if tiles == [:dead, :wall] do %>
            <div class="spacer" data-wall-break aria-hidden="true"></div>
          <% else %>
            <div class="tile-stack" data-wall-layers={Enum.count(tiles, &(not Utils.is_space?(&1)))}>
              <%= for {tile, i} <- Enum.with_index(Enum.reverse(tiles)) do %>
                <div
                  class={Utils.get_tile_class(tile, i, %{your_hand?: false})}
                  style={"--level: #{i}"}
                  data-wall-level={i}
                  data-wall-back={Utils.strip_attrs(tile) == :"1x"}
                ></div>
              <% end %>
            </div>
          <% end %>
      <% end %>
    </div>
    """
  end

end
