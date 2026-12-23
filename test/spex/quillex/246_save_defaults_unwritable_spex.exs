defmodule Quillex.SaveDefaultsUnwritableSpex do
  @moduledoc """
  View → Save Settings as Default into a config folder that cannot be
  written says so, and the editor carries on.

  The write's result was matched as `{:ok, path}`, so a refused write
  (`:eacces`) crashed the editor's root scene: no message, and the chrome
  restarted under the person's hands (QA B-329). By mouse, menu to button.
  """
  use SexySpex
  @moduletag timeout: 120_000

  alias ScenicMcp.Probes
  alias ScenicMcp.Query
  alias Quillex.TestHelpers.AppReset

  defp wait_until(fun, attempts \\ 50)
  defp wait_until(_fun, 0), do: false

  defp wait_until(fun, attempts) do
    if fun.() do
      true
    else
      Process.sleep(50)
      wait_until(fun, attempts - 1)
    end
  end

  setup_all do
    {:ok, _} = Application.ensure_all_started(:quillex)
    Process.sleep(1_000)
    AppReset.reset!()

    # A config home nobody may write into: the quillex folder cannot be made.
    previous = System.get_env("XDG_CONFIG_HOME")
    dir = Path.join(System.tmp_dir!(), "qlx_spex_ro_config_#{System.os_time(:microsecond)}")
    File.mkdir_p!(dir)
    File.chmod!(dir, 0o500)
    System.put_env("XDG_CONFIG_HOME", dir)

    on_exit(fn ->
      File.chmod!(dir, 0o700)
      File.rm_rf!(dir)
      if previous, do: System.put_env("XDG_CONFIG_HOME", previous)
      AppReset.reset!()
    end)

    {:ok, dir: dir}
  end

  spex "Save Settings as Default into an unwritable config folder",
    description: "the refusal is reported, nothing is written, the editor keeps working",
    tags: [:settings, :mouse] do
    scenario "by mouse: View ▸ Save Settings as Default ▸ Save as Default" do
      given_ "the Save Settings prompt, opened from the View menu", context do
        Probes.click_element("icon_menu_view")
        Process.sleep(300)
        Probes.click_element("icon_menu_view_save_default_settings")

        assert wait_until(fn -> Query.text_visible?("Save these settings as the default?") end),
               "the prompt did not open"

        {:ok, context}
      end

      when_ "the user clicks Save as Default", context do
        Probes.click_element("save_settings_prompt_btn_discard")
        {:ok, context}
      end

      then_ "the refusal is drawn, and nothing was written", context do
        assert wait_until(fn -> Query.text_visible?("permission denied") end),
               "no message said the settings could not be saved: #{Query.rendered_text()}"

        refute Query.text_visible?("Save these settings as the default?"),
               "the prompt is still up"

        refute File.exists?(Path.join([context.dir, "quillex", "settings.json"]))
        {:ok, context}
      end
    end
  end
end
