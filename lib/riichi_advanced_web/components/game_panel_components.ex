defmodule RiichiAdvancedWeb.GamePanelComponents do
  use Phoenix.Component
  import RiichiAdvancedWeb.Translations

  attr :controls, :string, required: true
  attr :label, :string, required: true
  attr :class, :string, default: nil
  attr :rule, :string, default: nil
  attr :icon, :atom, default: nil
  attr :icon_only, :boolean, default: false
  slot :inner_block

  def game_panel_button(assigns) do
    ~H"""
    <button
      type="button"
      class={["game-tool", @class]}
      data-game-panel={@controls}
      data-game-rule={@rule}
      aria-controls={@controls}
      aria-expanded="false"
      aria-label={@label}
      title={@label}
    >
      <.game_icon :if={@icon} name={@icon} />
      <%= if @inner_block != [] do %>
        {render_slot(@inner_block)}
      <% else %>
        <span :if={not @icon_only}>{@label}</span>
      <% end %>
    </button>
    """
  end

  def game_menu_label(lang, label) do
    short = Gettext.with_locale(RiichiAdvancedWeb.Gettext, lang, fn ->
      Gettext.dpgettext(RiichiAdvancedWeb.Gettext, "default", "Game menu", label)
    end)

    if short == label, do: t(lang, label), else: short
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :lang, :string, required: true
  attr :class, :string, default: nil
  attr :show_header, :boolean, default: true
  slot :inner_block, required: true

  def game_panel(assigns) do
    ~H"""
    <section
      id={@id}
      class={["game-panel", @class]}
      data-game-surface
      hidden
      tabindex="-1"
      aria-labelledby={@show_header && @id <> "-heading"}
      aria-label={not @show_header && @title}
    >
      <.game_panel_header :if={@show_header} id={@id} title={@title} lang={@lang} />
      <div class="game-panel-body">{render_slot(@inner_block)}</div>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :lang, :string, required: true

  def game_panel_header(assigns) do
    ~H"""
    <header class="game-panel-header">
      <h2 id={@id <> "-heading"}>{@title}</h2>
      <button type="button" class="game-panel-close" data-close-game-panel aria-label={t(@lang, "Close")}>
        <.game_icon name={:close} />
      </button>
    </header>
    """
  end

  attr :dice, :list, required: true
  attr :label, :string, default: nil

  def game_dice(assigns) do
    ~H"""
    <div :if={@dice != []} class="dice" role="img" aria-label={@label && "#{@label} #{Enum.join(@dice, ", ")}"}>
      <div :for={die <- @dice} class={["die", Enum.at(~w(one two three four five six), die - 1)]}></div>
    </div>
    """
  end

  attr :name, :atom, required: true, values: [:wall, :book, :sliders, :more, :language, :leave, :close, :info, :preview, :messages, :copy, :arrow_up_right, :target]

  def game_icon(assigns) do
    ~H"""
    <svg class="game-icon" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" focusable="false">
      <%= case @name do %>
        <% :wall -> %>
          <rect x="3" y="9" width="14" height="11" rx="1.8" />
          <path d="M7 9V6a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2h-2M3 16h14M9 14h2" />
        <% :book -> %>
          <path d="M12 6v14M12 6C9 4 5 4 3 5v14c2-1 6-1 9 1 3-2 7-2 9-1V5c-2-1-6-1-9 1Z" />
        <% :sliders -> %>
          <path d="M4 6h6m4 0h6M4 12h10m4 0h2M4 18h2m4 0h10" />
          <circle cx="12" cy="6" r="2" /><circle cx="16" cy="12" r="2" /><circle cx="8" cy="18" r="2" />
        <% :more -> %>
          <circle cx="5" cy="12" r="1" /><circle cx="12" cy="12" r="1" /><circle cx="19" cy="12" r="1" />
        <% :language -> %>
          <path d="M3 6h10M8 4v2M5 9c1 3 3 5 6 7M11 6c0 5-3 8-8 11M13 20l4-10 4 10m-6.5-3h5" />
        <% :leave -> %>
          <path d="M11 4H5a1 1 0 0 0-1 1v14a1 1 0 0 0 1 1h6M9 12h12m-4-4 4 4-4 4" />
        <% :close -> %>
          <path d="m6 6 12 12M6 18 18 6" />
        <% :info -> %>
          <circle cx="12" cy="12" r="8.5" /><path d="M12 11v5m0-8v.2" />
        <% :preview -> %>
          <path d="M2 12s3.5-6 10-6 10 6 10 6-3.5 6-10 6-10-6-10-6Z" /><circle cx="12" cy="12" r="2.5" />
        <% :messages -> %>
          <path d="M4 5h16v11H9l-5 3V5Zm4 4h8m-8 3h5" />
        <% :copy -> %>
          <rect x="8" y="8" width="11" height="12" rx="2" /><path d="M15 8V6a2 2 0 0 0-2-2H7a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h1" />
        <% :arrow_up_right -> %>
          <path d="m6 18 12-12M7 6h11v11" />
        <% :target -> %>
          <circle cx="12" cy="12" r="9" /><circle cx="12" cy="12" r="5" /><circle cx="12" cy="12" r="1" />
      <% end %>
    </svg>
    """
  end
end
