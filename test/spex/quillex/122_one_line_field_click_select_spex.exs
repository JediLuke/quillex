defmodule Quillex.OneLineFieldClickSelectSpex do
  @moduledoc """
  Double-click, triple-click and a drag select in one-line fields, as they
  do in the document (QA B-118).

  One-line fields (the find bar, the Save As name box) only ever placed the
  caret on a click: a double-clicked word could not be typed over, the key
  went into the middle of it (`untitled` → `untiQtled`).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    on_exit(fn ->
      AppReset.reset!()
      Enum.each(~w(bq bqq bqd), &File.rm(Path.join(File.cwd!(), &1)))
    end)

    :ok
  end

  defp wait_until(fun, attempts \\ 30)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(100)
      wait_until(fun, attempts - 1)
    end
  end

  # The picker is 70% of the window, centred; the name box's text row sits
  # 79 px above the modal's bottom and its text starts 28 px in
  # (scenic-widget-contrib FilePicker). A point ~3 characters into the name.
  defp in_name do
    {:ok, %{size: {w, h}}} = Scenic.ViewPort.info(:main_viewport)
    {w * 0.15 + 28 + 30, h * 0.85 - 79}
  end

  defp active_buf do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snapshot
  end

  defp picker_up?, do: Query.text_visible?("Cancel")

  # The reset buffer is `untitled`; a Ctrl+N one may be `untitled-2`, whose
  # double-clicked word is only `untitled`, so only the triple-click uses it.
  defp untitled_save_as(new?) do
    if new?, do: RealKeys.letter("n", [:ctrl])
    assert wait_until(fn -> active_buf().ref.path == nil and active_buf().lines == [""] end)
    RealKeys.letter("k", [])
    assert wait_until(fn -> active_buf().lines == ["k"] end)
    RealKeys.letter("s", [:ctrl, :shift])
    assert wait_until(&picker_up?/0), "Save As did not open"
    Process.sleep(600)
  end

  defp clicks(n) do
    {x, y} = in_name()
    Enum.each(1..n, fn _ -> Probes.click(x, y) end)
    Process.sleep(300)
  end

  defp type_and_save(name) do
    name |> String.graphemes() |> Enum.each(&RealKeys.letter(&1, []))
    Process.sleep(200)
    RealKeys.key(:key_enter)
  end

  # A drag from the name's first character to well past its end.
  defp drag_across_name do
    {:ok, %{size: {w, h}}} = Scenic.ViewPort.info(:main_viewport)
    {x0, y} = {w * 0.15 + 28 + 1, h * 0.85 - 79}
    Probes.mouse_down(x0, y)
    Enum.each(1..8, fn i -> Probes.send_mouse_move(x0 + i * 25, y) end)
    Probes.mouse_up(x0 + 200, y)
    Process.sleep(300)
  end

  spex "One-line fields: double-click selects a word, triple-click the line, a drag what it crosses",
    description: "Typing after a double/triple-click or a drag in the Save As name replaces it",
    tags: [:files, :save_as, :mouse, :text_field, :qa] do
    scenario "Double-click the name, type a new one" do
      given_ "an untitled buffer's Save As picker (name `untitled`)", context do
        untitled_save_as(false)
        {:ok, context}
      end

      when_ "we double-click inside the name and type `bq`, then Enter", context do
        clicks(2)
        type_and_save("bq")
        {:ok, context}
      end

      then_ "the file is saved as `bq`, not with `bq` inside `untitled`", context do
        path = Path.join(File.cwd!(), "bq")

        assert wait_until(fn -> File.exists?(path) end),
               "no `bq` saved: the double-click did not select the word " <>
                 "(saved as #{inspect(active_buf().ref.path)})"

        {:ok, context}
      end
    end

    scenario "Triple-click the name, type a new one" do
      given_ "another untitled buffer's Save As picker", context do
        untitled_save_as(true)
        {:ok, context}
      end

      when_ "we triple-click inside the name and type `bqq`, then Enter", context do
        clicks(3)
        type_and_save("bqq")
        {:ok, context}
      end

      then_ "the file is saved as `bqq`", context do
        path = Path.join(File.cwd!(), "bqq")

        assert wait_until(fn -> File.exists?(path) end),
               "no `bqq` saved: the triple-click did not select the line " <>
                 "(saved as #{inspect(active_buf().ref.path)})"

        {:ok, context}
      end
    end

    scenario "Drag across the name, type a new one" do
      given_ "another untitled buffer's Save As picker", context do
        untitled_save_as(true)
        {:ok, context}
      end

      when_ "we drag from the name's start to past its end and type `bqd`, then Enter",
            context do
        drag_across_name()
        type_and_save("bqd")
        {:ok, context}
      end

      then_ "the file is saved as `bqd`", context do
        path = Path.join(File.cwd!(), "bqd")

        assert wait_until(fn -> File.exists?(path) end),
               "no `bqd` saved: the drag did not select the name " <>
                 "(saved as #{inspect(active_buf().ref.path)})"

        {:ok, context}
      end
    end
  end
end
