defmodule RiichiAdvancedWeb.CenterpieceStatusBarComponent do
  use RiichiAdvancedWeb, :live_component
  import RiichiAdvancedWeb.Translations

  def mount(socket) do
    {:ok, socket}
  end

  def render(assigns) do
    ~H"""
    <div class={[@id, @compact && "game-hud-sticks"]}>
      <div class="tiles-left" :if={not @compact}>{@tiles_left}</div>
      <div class="honba-counter" :if={@display_honba} title={@compact && t(@lang, "Honba")}>{@honba}</div>
      <div class="riichi-stick-counter" :if={@display_riichi_sticks} title={@compact && t(@lang, "Riichi sticks")}>{@riichi_sticks}</div>
    </div>
    """
  end

  def handle_event("notify_ai", _assigns, socket) do
    GenServer.cast(socket.assigns.game_state, :notify_ai)
    {:noreply, socket}
  end
end
