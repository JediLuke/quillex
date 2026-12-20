defmodule Quillex.FoldKeysSpex do
  @moduledoc """
  B-026: Ctrl+Alt+[ (Toggle Fold) and Ctrl+Alt+] (Unfold All), the shortcuts
  the command list and Help overlay advertise, pressed the way a keyboard
  sends them. The driver names these keys `:key_leftbrace` and
  `:key_rightbrace`; the root once matched other names, so both did nothing.
  """
  use SexySpex

  alias Quillex.TestHelpers.RealKeys
  alias ScenicMcp.Probes

  setup_all do
    case Application.ensure_all_started(:quillex) do
      {:ok, _apps} -> :ok
      {:error, {:already_started, :quillex}} -> :ok
      {:error, reason} -> raise "Failed to start Quillex: #{inspect(reason)}"
    end

    Process.sleep(1_500)
    Quillex.TestHelpers.AppReset.reset!()

    {:ok, ref} =
      Quillex.Buffer.new(%{
        name: "fold-keys-spex.ex",
        data: [
          "defmodule FoldKeys.Sample do",
          "  def one do",
          "    :one",
          "  end",
          "end"
        ]
      })

    :ok = Quillex.Buffer.activate(ref)
    Process.sleep(700)
    :ok
  end

  defp folds do
    root = :sys.get_state(Process.whereis(Quillex.RootScene))
    {:ok, child} = Scenic.Scene.child(root, :buffer_pane)
    pid = if is_list(child), do: List.first(child), else: child
    :sys.get_state(pid).assigns.state.folds
  end

  spex "The fold shortcuts work from the keyboard",
    description: "Ctrl+Alt+[ folds the block at the cursor; Ctrl+Alt+] unfolds everything",
    tags: [:fold_keys, :keyboard] do
    scenario "Ctrl+Alt+[ folds line 1's block and Ctrl+Alt+] unfolds it" do
      given_ "the cursor on the first, foldable line and nothing folded", context do
        Probes.send_keys("home", [:ctrl])
        Process.sleep(300)
        assert folds() == MapSet.new()
        {:ok, context}
      end

      when_ "Ctrl+Alt+[ is pressed", context do
        RealKeys.chord(:key_leftbrace, [:ctrl, :alt])
        Process.sleep(400)
        {:ok, context}
      end

      then_ "the block under line 1 is folded", context do
        assert MapSet.member?(folds(), 1), "Ctrl+Alt+[ folded nothing: #{inspect(folds())}"
        {:ok, context}
      end

      when_ "Ctrl+Alt+] is pressed", context do
        RealKeys.chord(:key_rightbrace, [:ctrl, :alt])
        Process.sleep(400)
        {:ok, context}
      end

      then_ "nothing is folded", context do
        assert folds() == MapSet.new(), "Ctrl+Alt+] left folds: #{inspect(folds())}"
        {:ok, context}
      end
    end
  end
end
