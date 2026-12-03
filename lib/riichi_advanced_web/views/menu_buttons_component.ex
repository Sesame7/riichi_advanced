defmodule RiichiAdvancedWeb.MenuButtonsComponent do
  alias RiichiAdvanced.Constants
  use RiichiAdvancedWeb, :live_component
  use Gettext, backend: RiichiAdvancedWeb.Gettext
  import RiichiAdvancedWeb.GamePanelComponents
  import RiichiAdvancedWeb.Translations

  def mount(socket) do
    socket = assign(socket, :back_button, true)
    socket = assign(socket, :log_button, false)
    socket = assign(socket, :compact_game, false)
    socket = assign(socket, :inner_block, [])
    socket = assign(socket, :secondary, [])
    {:ok, socket}
  end

  def render(assigns) do
    ~H"""
    <div class={[@id, @compact_game && "game-toolbar"]}>
      <%= if @compact_game do %>
        <.game_panel_button controls="game-tools-menu" label={t(@lang, "More")} class="game-toolbar-more">
          <.game_icon name={:more} />
        </.game_panel_button>
        <.game_panel id="game-tools-menu" title={t(@lang, "More")} lang={@lang} class="game-menu game-tools-menu" show_header={false}>
          <.language_picker lang={@lang} labelled={true} />
          <div class="game-menu-primary">
            {render_slot(@inner_block)}
            <.game_panel_button :if={@back_button} controls="game-leave-panel" label={t(@lang, "Leave game")} class="game-option game-option-leave" icon={:leave}>
              <span>{game_menu_label(@lang, "Leave game")}</span>
            </.game_panel_button>
          </div>
          <div :if={@secondary != [] or @log_button} class="game-menu-secondary">
            {render_slot(@secondary)}
            <button :if={@log_button} type="button" class="game-option" phx-click="log" aria-label={t(@lang, "Copy replay")}>
              <.game_icon name={:copy} /><span>{game_menu_label(@lang, "Copy replay")}</span>
            </button>
          </div>
          <textarea :if={@log_button} id="game-log-copy" data-game-log-copy phx-update="ignore" rows="2" readonly hidden aria-label={t(@lang, "Copy replay")}></textarea>
        </.game_panel>
        <.game_panel :if={@back_button} id="game-leave-panel" title={t(@lang, "Leave game")} lang={@lang} class="game-menu">
          <p>{t(@lang, "Return to the room?")}</p>
          <div class="game-confirm-buttons">
            <button type="button" class="game-option" data-close-game-panel>{t(@lang, "Cancel")}</button>
            <button type="button" class="game-option game-option-leave" phx-click="back">
              <.game_icon name={:leave} />{t(@lang, "Leave game")}
            </button>
          </div>
        </.game_panel>
      <% else %>
        <div class="menu-items">
          <.language_picker lang={@lang} labelled={false} />
          <button :if={@log_button} class="log" phx-cancellable-click="log">{t(@lang, "Copy replay")}</button>
          {render_slot(@inner_block)}
        </div>
        <button :if={@back_button} class="back" phx-cancellable-click="back" aria-label={t(@lang, "Back")}>{t(@lang, "Back")}</button>
      <% end %>
    </div>
    """
  end

  defp language_picker(assigns) do
    ~H"""
    <div class="language-dropdown-container">
      <form class="language-dropdown" phx-change="change_language">
        <label :if={@labelled} for="language-dropdown">
          <.game_icon name={:language} /><span>{t(@lang, "Language")}</span>
        </label>
        <select id="language-dropdown" name="lang" aria-label={t(@lang, "Language")} data-remember-preference>
          <option :for={{name, code} <- Constants.langs()} value={code} selected={code == @lang}>{name}</option>
        </select>
      </form>
      <div :if={not @labelled}>
        <svg xmlns="http://www.w3.org/2000/svg" width="100%" height="100%" stroke="#000000" fill="#f4f0eb" viewBox="0 0 24 24">
          <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="m13 19 3.5-9 3.5 9m-6.125-2h5.25M3 7h7m0 0h2m-2 0c0 1.63-.793 3.926-2.239 5.655M7.5 6.818V5m.261 7.655C6.79 13.82 5.521 14.725 4 15m3.761-2.345L5 10m2.761 2.655L10.2 15"/>
        </svg>
      </div>
    </div>
    """
  end
end
