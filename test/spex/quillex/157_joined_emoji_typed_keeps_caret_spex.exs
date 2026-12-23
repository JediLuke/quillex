defmodule Quillex.JoinedEmojiTypedKeepsCaretSpex do
  @moduledoc """
  An emoji typed one codepoint at a time leaves the caret right after it
  (QA B-177).

  GLFW delivers an emoji picker's 👍🏽 as two codepoint events. The skin
  tone joins the thumb into one grapheme, but the caret still moved a
  column for it, so the next key landed after the following character:
  `abcd👍🏽xQ` instead of `abcd👍🏽Qx`. The document and the find bar's
  query (a contrib one-line field) both did it.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias Quillex.TestHelpers.AppReset
  alias Quillex.TestHelpers.RealKeys

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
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

  defp active_buf do
    {:ok, snapshot} = Quillex.Buffer.fetch(Quillex.Buffer.active())
    snapshot
  end

  defp type(text), do: text |> String.graphemes() |> Enum.each(&RealKeys.letter(&1, []))

  # `abcdx`, caret back before the `x`, then 👍🏽 as two events and a `q`.
  defp type_emoji_before_last_letter do
    type("abcdx")
    RealKeys.key(:key_left)
    Process.sleep(200)
    RealKeys.codepoints("👍🏽")
    Process.sleep(200)
    type("q")
  end

  spex "An emoji typed one codepoint at a time keeps the caret after it",
    description: "A skin tone joined onto the emoji before it adds no column",
    tags: [:typing, :unicode, :text_field, :qa] do
    scenario "In the document" do
      given_ "an empty document", context do
        assert wait_until(fn -> active_buf().lines == [""] end)
        {:ok, context}
      end

      when_ "we type `abcdx`, press Left, type 👍 then 🏽, then `q`", context do
        type_emoji_before_last_letter()
        {:ok, context}
      end

      then_ "the `q` is before the `x` and the caret after the `q`", context do
        assert wait_until(fn -> active_buf().lines == ["abcd👍🏽qx"] end),
               "typed into the document: #{inspect(active_buf().lines)}"

        assert active_buf().cursor == {1, 7}
        {:ok, context}
      end
    end

    scenario "In the find bar's query" do
      given_ "the find bar open on an empty query", context do
        AppReset.reset!()
        assert wait_until(fn -> active_buf().lines == [""] end)
        RealKeys.letter("f", [:ctrl])
        Process.sleep(500)
        {:ok, context}
      end

      when_ "we type `abcdx`, press Left, type 👍 then 🏽, then `q`", context do
        type_emoji_before_last_letter()
        {:ok, context}
      end

      then_ "the query is `abcd👍🏽qx`", context do
        assert wait_until(fn -> active_buf().search.query == "abcd👍🏽qx" end),
               "typed into the query: #{inspect(active_buf().search)}"

        RealKeys.key(:key_esc)
        {:ok, context}
      end
    end
  end
end
