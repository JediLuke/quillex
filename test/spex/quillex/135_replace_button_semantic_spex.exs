defmodule Quillex.ReplaceButtonSemanticSpex do
  @moduledoc """
  The find bar's Replace button is registered where it is drawn.

  The bar laid its Replace button out for the semantic layer with stale
  widths, 21 px left of the icon: a click on `replace_btn_bg` (a spex, or
  `qa clickables`) missed the bar and landed in the document (QA B-135).
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias Quillex.TestHelpers.AppReset

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()
    on_exit(fn -> AppReset.reset!() end)
    :ok
  end

  spex "a click on the semantic Replace button replaces one match",
    description: "replace_btn_bg is the drawn Replace icon",
    tags: [:find_bar, :replace, :mouse, :regression] do
    scenario "cat → bird, typed in the bar, then the Replace button clicked" do
      given_ "a replace bar searching for cat, the replacement field holding bird", context do
        {:ok, buf} = Quillex.Buffer.new(%{name: "replacebtn.txt", data: ["cat dog cat"]})
        :ok = Quillex.Buffer.activate(buf)
        Process.sleep(500)
        Probes.send_keys("h", [:ctrl])
        Process.sleep(900)
        Probes.send_keys("a", [:ctrl])
        Probes.send_text("cat")
        Process.sleep(500)
        Probes.send_keys("tab", [])
        Process.sleep(200)
        Probes.send_text("bird")
        Process.sleep(400)
        {:ok, Map.put(context, :buf, buf)}
      end

      when_ "we click the Replace button by its semantic id", context do
        Probes.click_element("replace_btn_bg")
        Process.sleep(600)
        {:ok, context}
      end

      then_ "the first cat is replaced, the second is not", context do
        {:ok, snap} = Quillex.Buffer.fetch(context.buf)
        assert snap.lines == ["bird dog cat"], "after the click: #{inspect(snap.lines)}"
        Probes.send_keys("escape", [])
        Process.sleep(300)
        {:ok, context}
      end
    end
  end
end
