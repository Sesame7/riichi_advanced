defmodule RiichiAdvancedWeb.GameActionTarget do
  @moduledoc false

  alias RiichiAdvanced.{GameState, Riichi, Utils}
  alias RiichiAdvanced.GameState.{Actions, Rules}

  @response_actions ~w(call win_by_discard win_by_draw win_by_call)
  @added_tile_marker "_action_target"

  def for_player(%{game_active: true, visible_screen: nil} = state, seat) do
    player = Map.fetch!(state.players, seat)

    case offered_buttons(player) do
      [] ->
        nil

      names ->
        buttons = Rules.get(state.rules_ref, "buttons", %{})

        effects =
          Enum.flat_map(names, fn name ->
            for [effect | _] <-
                  Actions.extract_actions(get_in(buttons, [name, "actions"]), @response_actions),
                do: effect
          end)

        target(state, seat, player, effects, buttons)
    end
  end

  def for_player(_state, _seat), do: nil

  defp offered_buttons(%{call_buttons: choices, choice: %{name: name}})
       when map_size(choices) > 0,
       do: [name]

  defp offered_buttons(player), do: player.buttons -- ["skip"]

  defp target(%{turn: seat} = state, seat, player, effects, _buttons) do
    if "win_by_draw" in effects do
      # The scoring engine uses the first draw. A separated opening draw is
      # visible even when scoring treats the whole starting hand as the win.
      tile =
        GameState.get_winning_tile(state, seat, :draw) ||
          case player.draw do
            [only] -> only
            _ -> nil
          end

      if faceup?(tile), do: {seat, {:draw, length(player.hand)}}
    end
  end

  defp target(state, seat, _player, effects, buttons) do
    case GameState.get_last_action(state) do
      %{action: :discard, seat: source, tile: tile}
      when source != seat and source == state.turn ->
        if "call" in effects or "win_by_discard" in effects do
          pond = state.players[source].pond
          index = length(pond) - 1
          # The discard is appended to this seat's pond. Verify it is still
          # there and public, including its exact red/ordinary tile identity.
          face = Enum.at(pond, index)

          if faceup?(face) and Utils.strip_attrs(face) == Utils.strip_attrs(tile),
            do: {source, {:discard, index}}
        end

      %{action: :call, seat: source} = call when source != seat ->
        if "win_by_call" in effects or "call" in effects do
          case call_target(state.players[source].calls, call, buttons) do
            nil -> nil
            target -> {source, target}
          end
        end

      _ ->
        nil
    end
  end

  defp call_target(calls, %{call_name: name, called_tile: tile, other_tiles: other}, buttons) do
    styles =
      for {button_name, button} <- buttons,
          Map.get(button, "call_name", button_name) == name,
          Actions.extract_actions(button["actions"], ["upgrade_call"]) != [],
          style <- Map.values(Map.get(button, "call_style", %{})) ++ [0..length(other)],
          do: style

    case styles do
      [] -> appended_call_target(calls, name, tile)
      _ -> upgraded_call_target(calls, name, tile, other, styles)
    end
  end

  defp appended_call_target(calls, name, tile) do
    index = length(calls) - 1

    with {^name, tiles} <- Enum.at(calls, index) do
      matching =
        for {face, position} <- Enum.with_index(tiles),
            faceup?(face) and Utils.strip_attrs(face) == Utils.strip_attrs(tile),
            do: position

      case matching do
        [0] when length(tiles) == 1 ->
          if name in Riichi.flower_names(), do: {:exposure, index}, else: {:meld, index, 0}

        [position] ->
          {:meld, index, position}

        [_ | _] ->
          {:meld_group, index}

        [] ->
          nil
      end
    else
      _ -> nil
    end
  end

  defp upgraded_call_target(calls, name, tile, other, styles) do
    # An upgrade replaces a meld in place. Replay only the rule's display
    # styling, tagging the added tile locally to distinguish identical faces.
    added = Utils.add_attr(tile, [@added_tile_marker])

    targets =
      for style <- styles,
          styled = Utils.style_call(style, other, added),
          {face, position} <- Enum.with_index(styled),
          @added_tile_marker in Utils.get_attrs(face),
          faceup?(face),
          expected = Utils.remove_attr(styled, [@added_tile_marker]),
          {{^name, ^expected}, index} <- Enum.with_index(calls),
          do: {:meld, index, position}

    case Enum.uniq(targets) do
      [target] -> target
      _ -> nil
    end
  end

  defp faceup?(tile) do
    Utils.is_tile(tile) and Utils.strip_attrs(tile) != :"1x" and not Utils.is_space?(tile) and
      Enum.all?(~w(facedown concealed), &(not Utils.has_attr?(tile, &1)))
  end
end
