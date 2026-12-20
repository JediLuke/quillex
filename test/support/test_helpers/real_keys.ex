defmodule Quillex.TestHelpers.RealKeys do
  @moduledoc """
  Press a letter the way a real keyboard delivers it.

  `ScenicMcp.Probes.send_keys/2` sends one key event and `send_text/1` sends
  bare codepoints. A physical keyboard sends both, in order: the modifiers go
  down, the key goes down, its codepoint follows (unless Ctrl, Alt or Meta is
  held), then everything comes back up. A bug where one component handles
  the key and another the codepoint, or where a modifier is ignored, only
  shows up with the whole sequence.

  This mirrors `stroke/3` in `qa/lib/qa_driver.exs`, the QA loop's driver.
  """

  alias ScenicMcp.Tools

  @key_gap_ms 30

  @doc """
  Press one letter `a`..`z` with `mods` held, e.g. `letter("d", [:ctrl])`.
  With `:shift` the codepoint is the capital, as on a US layout.
  """
  def letter(<<c>> = letter, mods) when c in ?a..?z and is_list(mods) do
    key = String.to_atom("key_" <> letter)

    codepoint =
      cond do
        Enum.any?(mods, &(&1 in [:ctrl, :alt, :meta])) -> nil
        :shift in mods -> String.upcase(letter)
        true -> letter
      end

    Enum.each(mods, &send!({:key, {modifier_key(&1), 1, []}}))
    send!({:key, {key, 1, mods}})
    if codepoint, do: send!({:codepoint, {codepoint, mods}})
    Process.sleep(@key_gap_ms)
    send!({:key, {key, 0, mods}})
    Enum.each(Enum.reverse(mods), &send!({:key, {modifier_key(&1), 0, mods}}))
    :ok
  end

  @doc """
  Press a non-letter key with Ctrl, Alt or Meta held, e.g.
  `chord(:key_leftbrace, [:ctrl, :alt])`. Such a chord sends no codepoint.
  Use the driver's key names (`scenic_driver_local/lib/from_port.ex`).
  """
  def chord(key, mods) when is_atom(key) and is_list(mods) do
    true = Enum.any?(mods, &(&1 in [:ctrl, :alt, :meta]))
    Enum.each(mods, &send!({:key, {modifier_key(&1), 1, []}}))
    send!({:key, {key, 1, mods}})
    Process.sleep(@key_gap_ms)
    send!({:key, {key, 0, mods}})
    Enum.each(Enum.reverse(mods), &send!({:key, {modifier_key(&1), 0, mods}}))
    :ok
  end

  @doc """
  Press a key that types nothing (an arrow, Home, End, …) with Shift held,
  e.g. `shift(:key_left)`, as a keyboard sends it.
  """
  def shift(key) when is_atom(key) do
    send!({:key, {:key_leftshift, 1, []}})
    send!({:key, {key, 1, [:shift]}})
    Process.sleep(@key_gap_ms)
    send!({:key, {key, 0, [:shift]}})
    send!({:key, {:key_leftshift, 0, [:shift]}})
    :ok
  end

  @doc """
  Hold a key that types nothing (an arrow, PgDn, …) long enough to auto-repeat:
  one press, `repeats` repeat events (`key_state` 2, as GLFW sends them) back
  to back, then the release. `mods` may be `[:shift]`, held throughout. One
  press plus `repeats` moves: `hold(:key_down, 4)` is Down ×5.
  """
  def hold(key, repeats, mods \\ []) when is_atom(key) and is_integer(repeats) do
    Enum.each(mods, &send!({:key, {modifier_key(&1), 1, []}}))
    send!({:key, {key, 1, mods}})
    for _ <- 1..repeats//1, do: send!({:key, {key, 2, mods}})
    send!({:key, {key, 0, mods}})
    Enum.each(Enum.reverse(mods), &send!({:key, {modifier_key(&1), 0, mods}}))
    :ok
  end

  @doc """
  Tap a key `n` times as fast as a keyboard can deliver it: modifiers down,
  then `n` press/release pairs back to back with no gap, then the modifiers
  up. `taps(:key_w, 5, [:ctrl])` is Ctrl+W tapped five times before the app
  has finished the first. No codepoints: use it for chords and bare keys.
  """
  def taps(key, n, mods \\ []) when is_atom(key) and is_integer(n) and n > 0 do
    Enum.each(mods, &send!({:key, {modifier_key(&1), 1, []}}))

    for _ <- 1..n do
      send!({:key, {key, 1, mods}})
      send!({:key, {key, 0, mods}})
    end

    Enum.each(Enum.reverse(mods), &send!({:key, {modifier_key(&1), 0, mods}}))
    :ok
  end

  @doc """
  Left-click at window point `{x, y}` with Shift held, the way GLFW reports
  it: Shift pressed on the keyboard and carried in the button event.
  """
  def shift_click(x, y) when is_number(x) and is_number(y) do
    send!({:key, {:key_leftshift, 1, []}})
    send!({:cursor_pos, {x, y}})
    send!({:cursor_button, {:btn_left, 1, [:shift], {x, y}}})
    Process.sleep(10)
    send!({:cursor_button, {:btn_left, 0, [:shift], {x, y}}})
    send!({:key, {:key_leftshift, 0, [:shift]}})
    :ok
  end

  @doc """
  Left-click at window point `{x, y}` with Ctrl held, the way GLFW reports
  it: Ctrl pressed on the keyboard and carried in the button event.
  """
  def ctrl_click(x, y) when is_number(x) and is_number(y) do
    send!({:key, {:key_leftctrl, 1, []}})
    send!({:cursor_pos, {x, y}})
    send!({:cursor_button, {:btn_left, 1, [:ctrl], {x, y}}})
    Process.sleep(10)
    send!({:cursor_button, {:btn_left, 0, [:ctrl], {x, y}}})
    send!({:key, {:key_leftctrl, 0, [:ctrl]}})
    :ok
  end

  @doc """
  Left-button drag from `{x1, y1}` to `{x2, y2}` in `steps` pointer moves,
  16 ms apart, as `qa drag` sends it.
  """
  def drag(x1, y1, x2, y2, steps \\ 12) do
    send!({:cursor_pos, {x1, y1}})
    send!({:cursor_button, {:btn_left, 1, [], {x1, y1}}})

    for i <- 1..steps do
      send!({:cursor_pos, {x1 + (x2 - x1) * i / steps, y1 + (y2 - y1) * i / steps}})
      Process.sleep(16)
    end

    send!({:cursor_button, {:btn_left, 0, [], {x2, y2}}})
    :ok
  end

  @doc """
  Left button up at `{x, y}` with no pointer move first, as GLFW reports a
  release (`Probes.mouse_up/2` sends a move before it, which hides a selection
  that only a move would update).
  """
  def release(x, y) when is_number(x) and is_number(y) do
    send!({:cursor_button, {:btn_left, 0, [], {x, y}}})
    :ok
  end

  @doc """
  Right-click at window point `{x, y}`: press and release, as GLFW reports it.
  """
  def right_click(x, y) when is_number(x) and is_number(y) do
    send!({:cursor_pos, {x, y}})
    send!({:cursor_button, {:btn_right, 1, [], {x, y}}})
    Process.sleep(10)
    send!({:cursor_button, {:btn_right, 0, [], {x, y}}})
    :ok
  end

  @doc """
  Press a named key with no modifiers, e.g. `key(:key_kpenter)`, or
  `key(:key_3, "3")` for a key that also types a character. Use the driver's
  key names (`scenic_driver_local/lib/from_port.ex`).
  """
  def key(key, codepoint \\ nil) when is_atom(key) do
    send!({:key, {key, 1, []}})
    if codepoint, do: send!({:codepoint, {codepoint, []}})
    Process.sleep(@key_gap_ms)
    send!({:key, {key, 0, []}})
    :ok
  end

  @doc """
  Type text that is off the US layout (emoji, accents, CJK) as an emoji
  picker or IME does through GLFW: one bare codepoint event per codepoint,
  no key event. `👍🏽` is two events.
  """
  def codepoints(text) when is_binary(text) do
    text
    |> String.codepoints()
    |> Enum.each(fn cp ->
      send!({:codepoint, {cp, []}})
      Process.sleep(@key_gap_ms)
    end)
  end

  defp send!(event), do: {:ok, :sent} = Tools.send_input(event)

  defp modifier_key(:shift), do: :key_leftshift
  defp modifier_key(:ctrl), do: :key_leftctrl
  defp modifier_key(:alt), do: :key_leftalt
  defp modifier_key(:meta), do: :key_leftmeta
end
