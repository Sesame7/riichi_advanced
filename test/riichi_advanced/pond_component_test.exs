defmodule RiichiAdvanced.PondComponentTest do
  use ExUnit.Case, async: true

  alias Phoenix.LiveView.Socket
  alias RiichiAdvanced.Utils
  alias RiichiAdvancedWeb.PondComponent

  @pond_faces ~w(1m 2m 3m 4m 5m 6m 7m 8m 9m 1p 2p 3p 4p 5p 6p 7p 8p 9p 1s 2s 3s 4s 5s 6s 7s 8s 9s)

  test "felt discard slots follow the seat and keep the continuation separate" do
    {:ok, socket} = PondComponent.mount(%Socket{assigns: %{__changed__: %{}}})
    pond = Enum.map(@pond_faces, &Utils.to_tile/1)

    for {seat, four_rows?, columns, primary, first_tail} <- [
      {:self, false, 8, ["3", "10"], 26},
      {:kamicha, false, 6, ["4", "8"], 26},
      {:shimocha, false, 6, ["4", "8"], 26},
      {:self, true, 6, ["4", "6"], 24}
    ] do
      assigns = Map.merge(socket.assigns, %{id: "pond #{seat}", pond: pond, direction: seat,
        four_rows?: four_rows?, felt_layout: true, riichi_index: 2})
      html = assigns |> PondComponent.render() |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()
      slots = Regex.scan(
        ~r/--felt-discard-row: (\d+); --felt-discard-column: (\d+)(?:; --felt-sideways-before: (\d+))?/,
        html,
        capture: :all_but_first
      )

      assert length(slots) == length(pond)
      assert Enum.at(slots, 2) == ["1", "3"]
      assert Enum.at(slots, 3) == ["1", "4", "1"]
      assert Enum.at(slots, columns) == ["2", "1"]
      assert Enum.at(slots, columns + 3) == ["2", "4"]
      assert Enum.at(slots, first_tail - 1) == primary
      assert Enum.at(slots, first_tail) == ["1", "1"]
      assert html =~ "secondary-pond"
      assert html =~ "sideways"
    end
  end

  test "historical and claimed discards do not replay the latest discard animation" do
    {:ok, socket} = PondComponent.mount(%Socket{assigns: %{__changed__: %{}}})
    assigns = %{id: "pond self", seat: :east, viewer: :east, pond: [:"2z"], riichi: false}

    {:ok, history} = PondComponent.update(assigns, socket)
    refute history.assigns.just_discarded?

    {:ok, marking} = PondComponent.update(%{assigns | riichi: true}, history)
    assert marking.assigns.riichi_index == 1
    refute marking.assigns.just_discarded?

    {:ok, discard} = PondComponent.update(%{assigns | riichi: true, pond: [:"2z", :"5p"]}, marking)
    assert discard.assigns.just_discarded?
    assert discard.assigns.riichi_index == 1
    ref = discard.assigns.discard_animation

    {:ok, claimed} = PondComponent.update(%{assigns | riichi: true}, discard)
    refute claimed.assigns.just_discarded?

    {:ok, next} = PondComponent.update(%{assigns | riichi: true, pond: [:"2z", :"6p"]}, claimed)
    assert next.assigns.just_discarded?
    assert next.assigns.discard_animation != ref
    assert {:ok, ^next} = PondComponent.update(%{reset_discard_animation: ref}, next)
    {:ok, settled} = PondComponent.update(%{reset_discard_animation: next.assigns.discard_animation}, next)
    refute settled.assigns.just_discarded?
  end
end
