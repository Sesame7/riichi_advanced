defmodule RiichiAdvancedWeb.CustomStyleComponent do
  alias RiichiAdvanced.Utils, as: Utils
  use RiichiAdvancedWeb, :live_component

  def render(assigns) do
    ~H"""
    <span></span>
    """
  end

  def tile_index_to_css(tile_name, index) do
    # sanitize
    tile_name = String.replace(tile_name, ~r/[^a-zA-Z0-9]/, "")
    # escape digits in css
    escaped_name = Regex.replace(~r/(\d)/, tile_name, "\\\\3\\1 ")
    if tile_name != "" do
      """
      div#container > input.tile-numbers-checkbox:checked ~ * div.tile.#{escaped_name}::after {
        content: "#{index}";
      }
      """
    else "" end
  end

  def sanitize_color(color) do
    if color =~ Utils.css_color_regex() do color else "transparent" end
  end
  def sanitize_index(index) do
    if index =~ ~r/^[a-zA-Z0-9]*$/ do index else "transparent" end
  end

  def update(%{style: style}, %{assigns: %{style: style}} = socket), do: {:ok, socket}
  def update(%{style: style}, socket) do
    tile_index_css = Enum.map_join(Map.get(style, "tile_indices", []), "\n", fn {tile, index} ->
      tile_index_to_css(tile, sanitize_index(index))
    end)

    tile_back_css = if Map.has_key?(style, "tile_back_color") do
      color = sanitize_color(style["tile_back_color"])
      """
      main {
        --tile-back: #{color};
        --tile-back-side: #{color};
      }
      div.tile.\\31 x {
        background-image: none;
        background-color: #{color};
      }
      """
    else "" end
    tile_back_side_css = if Map.has_key?(style, "tile_back_side_color") do
      color = sanitize_color(style["tile_back_side_color"])
      """
      main {
        --tile-back-side: #{color};
      }
      """
    else "" end
    tablecloth_css = if Map.has_key?(style, "tablecloth_color") do
      color = sanitize_color(style["tablecloth_color"])
      """
      main {
        --bg-color: #{color};
        --table-color: #{color};
      }
      """
    else "" end
    tablecloth_css_2 = if Map.has_key?(style, "tablecloth_color_2") do
      color = sanitize_color(style["tablecloth_color_2"])
      """
      main {
        --bg-color-light: #{color};
        --table-light: #{color};
      }
      """
    else "" end
    css = Enum.join([tile_index_css, tile_back_css, tile_back_side_css, tablecloth_css, tablecloth_css_2], "\n")

    {:ok, socket |> assign(:style, style) |> push_event("set-style", %{css: css})}
  end
end
