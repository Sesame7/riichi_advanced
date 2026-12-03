defmodule RiichiAdvancedWeb.LanPreferences do
  alias RiichiAdvanced.Constants
  import Phoenix.LiveView, only: [get_connect_params: 1]

  def with_defaults(params, socket) do
    case get_connect_params(socket) do
      %{"preferences" => preferences} when is_map(preferences) ->
        nickname = preferences["nickname"]

        Map.merge(
          %{
            "nickname" => if(is_binary(nickname), do: nickname, else: ""),
            "lang" => supported_value(Constants.langs(), 1, preferences["lang"], "en"),
            "ruleset" =>
              supported_value(Constants.available_rulesets(), 0, preferences["ruleset"], "riichi")
          },
          params
        )

      _ ->
        params
    end
  end

  defp supported_value(options, index, value, default) do
    if List.keymember?(options, value, index), do: value, else: default
  end
end
