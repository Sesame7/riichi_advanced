defmodule RiichiAdvancedWeb.RulesPopoverComponent do
  use RiichiAdvancedWeb, :live_component
  use Gettext, backend: RiichiAdvancedWeb.Gettext
  import RiichiAdvancedWeb.GamePanelComponents
  import RiichiAdvancedWeb.Translations

  @scoring_categories ["1 Han", "2 Han", "3+ Han", "Yakuman"]

  def mount(socket) do
    socket = assign(socket, :rules_text, %{})
    socket = assign(socket, :rules_text_order, [])
    socket = assign(socket, :panel_mode, false)
    {:ok, socket}
  end

  def render(assigns) do
    assigns = assign(assigns, :categories, categories(assigns.rules_text, assigns.rules_text_order))

    ~H"""
    <div class="rules-region">
      <.game_panel :if={@panel_mode} id={@id} title={t(@lang, "Rules and scoring")} lang={@lang} class="game-help">
        <select class="game-rule-picker" data-game-rule-picker aria-label={t(@lang, "Rules and scoring")}>
          <option :for={name <- @categories} value={name}>{dt(@lang, name)}</option>
        </select>
        <div :for={name <- @categories} class="game-rule-category" data-rule-category={name} data-rule-title={dt(@lang, name)} hidden>
          <div class="game-rule-entries">
            <.rule_entries rules={@rules_text[name]} lang={@lang} />
          </div>
        </div>
      </.game_panel>
      <div :if={not @panel_mode} class="rules-wrapper">
        <%= for rules_text_name <- @categories do %>
          <% rules_id = "rules-popover-radio-#{String.replace(rules_text_name, " ", "-")}" %>
          <input type="radio" id={rules_id} name="rules-popover-tab" class="rules-popover-radio" phx-update="ignore">
          <label for={rules_id} class={"lang-#{@lang}"}><%= dt(@lang, rules_text_name) %></label>
          <div class="rules-popover-container" phx-click="noop">
            <div class="rules-popover">
              <.rule_entries rules={@rules_text[rules_text_name]} lang={@lang} />
            </div>
          </div>
        <% end %>
        <input type="radio" id="rules-popover-unselect" name="rules-popover-tab" class="rules-popover-unselect" phx-update="ignore">
        <label for="rules-popover-unselect"></label>
      </div>
    </div>
    """
  end

  defp rule_entries(assigns) do
    ~H"""
    <%= for {title, {text, vars, priority}} <- Enum.sort_by(@rules, fn {_title, {text, _vars, priority}} -> {priority, text |> Enum.join("\n") |> String.length()} end) do %>
      <div class={["rules-popover-rule", priority < 0 && "full-width"]}>
        <div class="rules-popover-title"><%= dt(@lang, title, vars) %></div>
        <div class="rules-popover-text"><%= raw Enum.map_join(text, "\n", &dt(@lang, &1, vars)) %></div>
      </div>
    <% end %>
    """
  end

  def shortcuts(rules_text, rules_text_order) do
    categories = categories(rules_text, rules_text_order)
    preferred = Enum.filter(["Rules", "Tiles" | @scoring_categories], &(&1 in categories))
    Enum.uniq(preferred ++ categories)
  end

  defp categories(rules_text, rules_text_order) do
    Enum.filter(rules_text_order, fn name -> not Enum.empty?(Map.get(rules_text, name, [])) end)
  end
end
