# QaDriver — compiled into the running QA node by `qa/bin/qa`, never into
# the application. It lives outside `elixirc_paths`, so the boundary compiler
# never sees it and it can reach anything a tester needs.
#
# The one rule it exists to keep: input arrives the way a real keyboard and
# mouse deliver it. GLFW reports a printable key as a key press, then a
# codepoint, then a key release — with Shift held for capitals and shifted
# symbols, and with no codepoint at all for Ctrl/Alt/Meta chords. scenic_mcp's
# `send_text` sends bare codepoints, which hides every bug where the editor
# and a global shortcut both see the same keystroke. Its mouse clicks carry no
# modifiers, so Shift+click is built here from raw events too.
defmodule QaDriver do
  alias ScenicMcp.Tools
  alias Quillex.Buffer, as: BufferAPI

  @key_gap_ms 12
  # qa/bin/qa sets QA_TMP: /tmp/quillex_qa by hand, /tmp/quillex_loop_<role> in the dev loop
  @qa_tmp System.get_env("QA_TMP", "/tmp/quillex_qa")
  @real_home "/home/jedi"
  @worktree Path.expand("../..", __DIR__)

  # ── keyboard ──────────────────────────────────────────────────────────────

  @doc "Type text like a person at a US keyboard. `\\n` is Enter, `\\t` is Tab."
  def type(text) when is_binary(text) do
    text |> String.graphemes() |> Enum.each(&type_grapheme/1)
    :ok
  end

  @doc """
  Press one key or chord: "esc", "enter", "tab", "shift+tab", "ctrl+v",
  "ctrl+shift+z", "home", "ctrl+end", "shift+down", "f3", "page_down".
  A printable key without Ctrl/Alt/Meta also delivers its codepoint, as a
  real keyboard does.
  """
  def key(spec) when is_binary(spec) do
    {mods, name} = parse_chord(spec)

    case char_key(name) do
      {atom, char_mods, char} ->
        mods = Enum.uniq(mods ++ char_mods)
        codepoint = if Enum.any?(mods, &(&1 in [:ctrl, :alt, :meta])), do: nil, else: char
        stroke(atom, mods, codepoint)

      nil ->
        stroke(named_key!(name), mods, nil)
    end

    :ok
  end

  @doc "Send a raw Scenic input event, e.g. {:key, {:key_slash, 1, [:shift]}}."
  def raw(event), do: send_input(event)

  defp type_grapheme("\n"), do: stroke(:key_enter, [], nil)
  defp type_grapheme("\t"), do: stroke(:key_tab, [], nil)

  defp type_grapheme(g) do
    case char_key(g) do
      {atom, mods, char} -> stroke(atom, mods, char)
      # Anything off the US layout (accents, emoji, CJK) arrives the way an
      # IME or compose key delivers it: a codepoint with no key event.
      nil -> send_input({:codepoint, {g, []}})
    end

    Process.sleep(@key_gap_ms)
  end

  defp stroke(atom, mods, codepoint) do
    Enum.each(mods, &send_input({:key, {modifier_key(&1), 1, []}}))
    send_input({:key, {atom, 1, mods}})
    if codepoint, do: send_input({:codepoint, {codepoint, mods}})
    Process.sleep(@key_gap_ms)
    send_input({:key, {atom, 0, mods}})
    Enum.each(Enum.reverse(mods), &send_input({:key, {modifier_key(&1), 0, mods}}))
  end

  defp modifier_key(:shift), do: :key_leftshift
  defp modifier_key(:ctrl), do: :key_leftctrl
  defp modifier_key(:alt), do: :key_leftalt
  defp modifier_key(:meta), do: :key_leftmeta

  defp parse_chord(spec) do
    parts = String.split(spec, "+")
    # "ctrl++" and "+" mean the plus key itself.
    {mod_parts, [name]} =
      case parts do
        [""] -> {[], ["+"]}
        _ -> if List.last(parts) == "", do: {Enum.drop(parts, -2), ["+"]}, else: Enum.split(parts, -1)
      end

    {Enum.map(mod_parts, &parse_mod/1), name}
  end

  defp parse_mod(m) do
    case String.downcase(m) do
      "shift" -> :shift
      c when c in ["ctrl", "control"] -> :ctrl
      "alt" -> :alt
      c when c in ["meta", "super", "cmd"] -> :meta
      other -> raise ArgumentError, "unknown modifier #{inspect(other)}"
    end
  end

  defp parse_mods(""), do: []
  defp parse_mods(spec), do: spec |> String.split("+") |> Enum.map(&parse_mod/1)

  @named %{
    "esc" => :key_esc, "escape" => :key_esc, "enter" => :key_enter, "return" => :key_enter,
    "tab" => :key_tab, "backspace" => :key_backspace, "bs" => :key_backspace,
    "delete" => :key_delete, "del" => :key_delete, "insert" => :key_insert,
    "up" => :key_up, "down" => :key_down, "left" => :key_left, "right" => :key_right,
    "home" => :key_home, "end" => :key_end, "space" => :key_space,
    "page_up" => :key_pageup, "pageup" => :key_pageup, "pgup" => :key_pageup,
    "page_down" => :key_pagedown, "pagedown" => :key_pagedown, "pgdn" => :key_pagedown
  }

  defp named_key!("space"), do: :key_space

  defp named_key!(name) do
    down = String.downcase(name)

    cond do
      Map.has_key?(@named, down) -> @named[down]
      Regex.match?(~r/^f([1-9]|1[0-2])$/, down) -> String.to_atom("key_" <> down)
      String.starts_with?(down, "key_") -> String.to_existing_atom(down)
      true -> raise ArgumentError, "unknown key #{inspect(name)}"
    end
  end

  @shifted_digits %{")" => "0", "!" => "1", "@" => "2", "#" => "3", "$" => "4",
                    "%" => "5", "^" => "6", "&" => "7", "*" => "8", "(" => "9"}
  @punct %{
    " " => {:key_space, false}, "-" => {:key_minus, false}, "_" => {:key_minus, true},
    "=" => {:key_equal, false}, "+" => {:key_equal, true},
    "[" => {:key_leftbrace, false}, "{" => {:key_leftbrace, true},
    "]" => {:key_rightbrace, false}, "}" => {:key_rightbrace, true},
    "\\" => {:key_backslash, false}, "|" => {:key_backslash, true},
    ";" => {:key_semicolon, false}, ":" => {:key_semicolon, true},
    "'" => {:key_apostrophe, false}, "\"" => {:key_apostrophe, true},
    "," => {:key_comma, false}, "<" => {:key_comma, true},
    "." => {:key_dot, false}, ">" => {:key_dot, true},
    "/" => {:key_slash, false}, "?" => {:key_slash, true},
    "`" => {:key_grave, false}, "~" => {:key_grave, true}
  }

  # {key atom, modifiers the layout adds, codepoint} for a printable US key.
  defp char_key(<<c>> = g) when c in ?a..?z, do: {String.to_atom("key_" <> g), [], g}
  defp char_key(<<c>> = g) when c in ?A..?Z,
    do: {String.to_atom("key_" <> String.downcase(g)), [:shift], g}
  defp char_key(<<c>> = g) when c in ?0..?9, do: {String.to_atom("key_" <> g), [], g}

  defp char_key(g) do
    cond do
      d = @shifted_digits[g] -> {String.to_atom("key_" <> d), [:shift], g}
      p = @punct[g] -> {elem(p, 0), if(elem(p, 1), do: [:shift], else: []), g}
      true -> nil
    end
  end

  # ── mouse ─────────────────────────────────────────────────────────────────
  # Built from raw events, so a held modifier is both pressed on the keyboard
  # and carried in the button event, the way GLFW reports Shift+click.

  @buttons %{"left" => :btn_left, "right" => :btn_right, "middle" => :btn_middle}

  def click(x, y, button \\ "left", mods \\ "") do
    mods = parse_mods(mods)
    btn = Map.fetch!(@buttons, button)
    with_mods(mods, fn ->
      send_input({:cursor_pos, {x, y}})
      send_input({:cursor_button, {btn, 1, mods, {x, y}}})
      Process.sleep(10)
      send_input({:cursor_button, {btn, 0, mods, {x, y}}})
    end)
  end

  @doc "Two or three clicks at one spot, 60 ms apart: a double or triple click."
  def multi_click(x, y, n) do
    for i <- 1..n do
      click(x, y)
      if i < n, do: Process.sleep(60)
    end

    :ok
  end

  def move(x, y), do: send_input({:cursor_pos, {x, y}})

  def drag(x1, y1, x2, y2, steps \\ 12, mods \\ "") do
    mods = parse_mods(mods)
    with_mods(mods, fn ->
      send_input({:cursor_pos, {x1, y1}})
      send_input({:cursor_button, {:btn_left, 1, mods, {x1, y1}}})

      for i <- 1..steps do
        send_input({:cursor_pos, {x1 + (x2 - x1) * i / steps, y1 + (y2 - y1) * i / steps}})
        Process.sleep(16)
      end

      send_input({:cursor_button, {:btn_left, 0, mods, {x2, y2}}})
    end)
  end

  def scroll(dx, dy, x, y), do: send_input({:cursor_scroll, {{dx, dy}, {x, y}}})

  defp with_mods(mods, fun) do
    Enum.each(mods, &send_input({:key, {modifier_key(&1), 1, []}}))
    fun.()
    Enum.each(Enum.reverse(mods), &send_input({:key, {modifier_key(&1), 0, mods}}))
    :ok
  end

  # ── observation ───────────────────────────────────────────────────────────

  @doc "Every open buffer, in tab order; `*` marks the active one."
  def buffers do
    active = BufferAPI.active()

    BufferAPI.list()
    |> Enum.with_index(1)
    |> Enum.each(fn {ref, i} ->
      {:ok, snap} = BufferAPI.fetch(ref)
      mark = if active && active.uuid == ref.uuid, do: "*", else: " "

      IO.puts(
        "#{mark}#{i}  #{inspect(ref.name)}  path=#{inspect(ref.path)}  dirty=#{ref.dirty?}" <>
          " ro=#{ref.read_only?} ext=#{inspect(ref.external_change)}  lines=#{length(snap.lines)}" <>
          " cursor=#{inspect(snap.cursor)} sel=#{inspect(snap.selection)}"
      )
    end)
  end

  @doc """
  The active buffer's text from line `from`, `count` lines, each shown with
  `inspect` so tabs, CRs and trailing spaces are visible. Line and column
  numbers are 1-based, as the buffer stores them.
  """
  def buf(from \\ 1, count \\ 40) do
    ref = BufferAPI.active()
    {:ok, snap} = BufferAPI.fetch(ref)
    total = length(snap.lines)

    IO.puts(
      "#{inspect(ref.name)} path=#{inspect(ref.path)} dirty=#{ref.dirty?} lines=#{total}" <>
        " cursor=#{inspect(snap.cursor)} sel=#{inspect(snap.selection)}"
    )

    if snap.search.query, do: IO.puts("search=#{inspect(snap.search)}")

    snap.lines
    |> Enum.with_index(1)
    |> Enum.slice(from - 1, count)
    |> Enum.each(fn {line, n} -> IO.puts(String.pad_leading("#{n}", 5) <> " │ " <> inspect(line)) end)

    if from - 1 + count < total, do: IO.puts("  … #{total - (from - 1 + count)} more")
  end

  def view do
    IO.inspect(Quillex.RadixCache.ViewStore.get_state(), pretty: true, limit: 200, printable_limit: 200)
    :ok
  end

  @doc """
  Everything clickable on screen right now, as `id  {x, y}` (window pixels,
  the centre of the part you can see), top to bottom.

  Not scenic_mcp's semantic table: its graph entries leave out where the
  component sits (file-tree rows came out 62 px too high), and nothing is
  ever deleted from it (closed tabs, closed menus and dead scenes linger).
  Two sources instead:

  - Primitives that take clicks, from the viewport's input lists: the data
    Scenic's own hit-testing uses, so position, scroll and clipping are exact.
    Each centre is hit-tested; `(covered by X)` means a click there lands on X.
  - The ids contrib widgets publish themselves (`:icon_menu_file`,
    `tab_bar_close_<id>`, `item_text_<path>`), kept only while their widget
    is alive and shows them. Tree ids take their row's live position.

  Rows scrolled out of view are left out. Drawn-only things (text, icons)
  without their own click target are not listed.
  """
  def clickables do
    {:ok, vp} = Tools.viewport_state()
    {:ok, vp_info} = Tools.viewport_info()
    live = live_widgets(vp)

    hits = vp |> input_targets() |> Enum.map(&check_hit(&1, vp_info))
    hit_ids = MapSet.new(hits, & &1.id)

    published =
      for {{key, id}, %Scenic.Semantic.Compiler.Entry{clickable: true} = e} <- :ets.tab2list(vp.semantic_table),
          is_atom(key),
          not MapSet.member?(hit_ids, id),
          # Menu dividers are published as items but do nothing.
          not String.ends_with?(to_string(id), "divider"),
          target = published_target(key, id, e, live, hits),
          do: target

    (hits ++ published)
    |> Enum.sort_by(fn %{center: {x, y}} -> {round(y), x} end)
    |> Enum.each(fn %{id: id, center: {x, y}} = t ->
      IO.puts("#{inspect(id)}  {#{round(x)}, #{round(y)}}#{if t[:note], do: "  (#{t.note})"}")
    end)
  end

  # Walk the input lists from the root as ViewPort.find_point does: a
  # component's transform and scissor carry down to everything inside it.
  defp input_targets(vp) do
    {w, h} = vp.size
    walk_inputs(vp.input_lists, "_root_", Scenic.Math.Matrix.identity(), [{0, 0, w, h}])
  end

  defp walk_inputs(lists, name, parent_tx, clips) do
    {list, _types, _caller} = Map.fetch!(lists, name)

    Enum.flat_map(list, fn
      {Scenic.Primitive.Component, child, local_tx, _pid, _uid, _id, scissor} ->
        if Map.has_key?(lists, child) do
          tx = Scenic.Math.Matrix.mul(parent_tx, local_tx)
          walk_inputs(lists, child, tx, clips ++ scissor_boxes(scissor, parent_tx))
        else
          []
        end

      {module, data, local_tx, _pid, types, id, scissor} ->
        tx = Scenic.Math.Matrix.mul(parent_tx, local_tx)

        with true <- id != nil and :cursor_button in List.wrap(types),
             {:ok, box} <- local_box(module, data),
             {:ok, visible} <- intersect([project_box(box, tx) | clips ++ scissor_boxes(scissor, parent_tx)]) do
          [%{id: id, box: visible, center: box_center(visible), hit_test: true}]
        else
          _ -> []
        end
    end)
  end

  defp local_box(Scenic.Primitive.Rectangle, {w, h}), do: {:ok, norm_box(0, 0, w, h)}
  defp local_box(Scenic.Primitive.RoundedRectangle, {w, h, _r}), do: {:ok, norm_box(0, 0, w, h)}
  defp local_box(Scenic.Primitive.Circle, r), do: {:ok, {-r, -r, r, r}}
  defp local_box(Scenic.Primitive.Ellipse, {rx, ry}), do: {:ok, {-rx, -ry, rx, ry}}
  defp local_box(Scenic.Primitive.Sector, {r, _a}), do: {:ok, {-r, -r, r, r}}
  defp local_box(Scenic.Primitive.Arc, {r, _a}), do: {:ok, {-r, -r, r, r}}

  defp local_box(module, points)
       when module in [Scenic.Primitive.Triangle, Scenic.Primitive.Quad, Scenic.Primitive.Line] do
    {xs, ys} = points |> Tuple.to_list() |> Enum.unzip()
    {:ok, {Enum.min(xs), Enum.min(ys), Enum.max(xs), Enum.max(ys)}}
  end

  defp local_box(_module, _data), do: :unknown

  defp norm_box(x, y, w, h), do: {min(x, x + w), min(y, y + h), max(x, x + w), max(y, y + h)}

  defp project_box({x0, y0, x1, y1}, tx) do
    {xs, ys} =
      [{x0, y0}, {x1, y0}, {x0, y1}, {x1, y1}]
      |> Enum.map(&Scenic.Math.Matrix.project_vector(tx, &1))
      |> Enum.unzip()

    {Enum.min(xs), Enum.min(ys), Enum.max(xs), Enum.max(ys)}
  end

  defp scissor_boxes(nil, _parent_tx), do: []
  defp scissor_boxes({stx, w, h}, parent_tx), do: scissor_boxes([{stx, w, h}], parent_tx)

  defp scissor_boxes(scissors, parent_tx) when is_list(scissors),
    do: Enum.map(scissors, fn {stx, w, h} -> project_box({0, 0, w, h}, Scenic.Math.Matrix.mul(parent_tx, stx)) end)

  defp intersect(boxes) do
    {x0, y0, x1, y1} =
      Enum.reduce(boxes, fn {a0, b0, a1, b1}, {c0, d0, c1, d1} ->
        {max(a0, c0), max(b0, d0), min(a1, c1), min(b1, d1)}
      end)

    if x1 > x0 and y1 > y0, do: {:ok, {x0, y0, x1, y1}}, else: :clipped
  end

  defp box_center({x0, y0, x1, y1}), do: {(x0 + x1) / 2, (y0 + y1) / 2}

  # Where a click at the centre would really land, for targets Scenic
  # hit-tests. Widgets that hit-test themselves can't be checked this way.
  defp check_hit(%{hit_test: true, id: id, center: center} = t, vp_info) do
    case Scenic.ViewPort.find_point(vp_info, center) do
      {:ok, _pid, ^id} -> t
      {:ok, _pid, other} -> Map.put(t, :note, "covered by #{inspect(other)}")
      {:error, :not_found} -> Map.put(t, :note, "hit-test finds nothing here")
    end
  end

  defp check_hit(t, _vp_info), do: t

  # The widgets that publish their own ids, and the key each publishes under.
  @publishers %{
    icon_menu: ScenicWidgets.IconMenu,
    tab_bar: ScenicWidgets.TabBar,
    side_nav: ScenicWidgets.SideNav,
    search_bar: ScenicWidgets.SearchBar,
    search_pane: ScenicWidgets.SearchPane,
    menu_bar: ScenicWidgets.MenuBar
  }

  defp live_widgets(vp) do
    modules = Map.new(@publishers, fn {key, mod} -> {mod, key} end)

    for {pid, {_id, _parent, mod}} <- vp.scenes_by_pid, key = modules[mod], into: %{} do
      {key, :sys.get_state(pid, 2000).assigns}
    end
  end

  # A published entry, if its widget is alive and still shows it.
  defp published_target(key, id, entry, live, hits) do
    with %{} = assigns <- Map.get(live, key),
         {:ok, target} <- current_published(key, id, entry, assigns, hits) do
      target
    else
      _ -> nil
    end
  end

  defp current_published(:icon_menu, id, %{role: :menuitem} = e, %{state: state}, _hits) do
    with menu when menu != nil <- state.active_menu,
         %{} = dropdown <- Map.get(state.dropdown_bounds, menu),
         true <-
           Enum.any?(dropdown.items, fn {item_id, b} ->
             id == String.to_atom("icon_menu_#{menu}_#{item_id}") and
               ScenicWidgets.Menu.Dropdown.visible?(dropdown, b)
           end) do
      published_box(id, e)
    else
      _ -> :gone
    end
  end

  defp current_published(:tab_bar, id, e, %{state: state}, _hits) do
    tab_id = id |> to_string() |> String.replace_prefix("tab_bar_close_", "") |> String.replace_prefix("tab_bar_", "")

    if Enum.any?(state.tabs, &(&1.id == tab_id)) and ScenicWidgets.TabBar.State.tab_visible?(state, tab_id),
      do: published_box(id, e),
      else: :gone
  end

  # Tree ids: shown only while their row is laid out, and placed on the row
  # Scenic hit-tests (exact, scroll included), keeping the published x.
  defp current_published(:side_nav, id, e, %{state: state}, hits) do
    path = id |> to_string() |> String.replace_prefix("item_text_", "") |> String.replace_prefix("chevron_", "")
    row = Enum.find(hits, &(&1.id == {:row_click, path}))

    cond do
      not Map.has_key?(state.item_bounds, path) or row == nil ->
        :gone

      true ->
        {x0, y0, x1, y1} = row.box
        {px, _py} = box_center(published_box_raw(e))
        # A row under a context menu's shield is covered for its ids too.
        target = %{id: id, center: {px |> max(x0) |> min(x1), (y0 + y1) / 2}}
        {:ok, if(row[:note], do: Map.put(target, :note, row.note), else: target)}
    end
  end

  defp current_published(:search_bar, id, e, %{state: state}, _hits) do
    if id in [:replace_btn_bg, :replace_all_btn_bg] and not state.replace_mode,
      do: :gone,
      else: published_box(id, e)
  end

  defp current_published(_key, id, e, _assigns, _hits), do: published_box(id, e)

  defp published_box(id, e), do: {:ok, %{id: id, center: box_center(published_box_raw(e))}}

  defp published_box_raw(%{screen_bounds: %{left: l, top: t, width: w, height: h}}),
    do: {l, t, l + w, t + h}

  def text, do: ScenicMcp.Query.rendered_text_list() |> Enum.each(&IO.puts/1)

  # ── isolation ─────────────────────────────────────────────────────────────

  @doc """
  The app's own view of the sandbox. `qa up` kills the app unless every line
  passes, so these are the facts the loop's safety rests on.
  """
  def isolation do
    {uid, 0} = System.cmd("id", ["-u"])
    run_dir = "/run/user/" <> String.trim(uid)
    # The toolchain, plus the one directory that leads to this checkout (and,
    # in the dev loop, to the shared Xvfb tools beside it).
    bound = MapSet.new([".asdf", ".mix", ".hex", @worktree |> Path.relative_to(@real_home) |> Path.split() |> hd()])

    checks = [
      {"HOME is #{@qa_tmp}/home", System.user_home!() == @qa_tmp <> "/home"},
      {"cwd is the fixture tree #{@qa_tmp}/files", File.cwd!() == @qa_tmp <> "/files"},
      {"config dir is under #{@qa_tmp}", String.starts_with?(Quillex.ConfigDir.path(), @qa_tmp <> "/")},
      {"#{@real_home} holds only the bound toolchain and QA checkouts",
       MapSet.subset?(MapSet.new(File.ls!(@real_home)), bound)},
      {"~/.config/quillex does not exist in here", not File.exists?(@real_home <> "/.config/quillex")},
      {"the user's quillex checkouts do not exist in here",
       not File.exists?(@real_home <> "/workbench/flx/quillex/mix.exs") and
         not File.exists?(@real_home <> "/Telamon/telamon-home-backup/workbench/flx/quillex/mix.exs")},
      {"this checkout's source is read-only", write_refused?(Path.join(@worktree, "qa_isolation_probe"))},
      {"its dependencies are read-only", write_refused?(Path.join(@worktree, "deps/qa_isolation_probe"))},
      {"/etc is read-only", write_refused?("/etc/qa_isolation_probe")},
      {"a write into the hidden home fails rather than vanishing",
       write_refused?(@real_home <> "/qa_isolation_probe")},
      {"the fixture tree is writable", write_allowed?(@qa_tmp <> "/files/.qa_isolation_probe")},
      {"#{run_dir} (Wayland, D-Bus) is empty", File.ls!(run_dir) == []},
      {"no WAYLAND_DISPLAY or D-Bus address in the environment",
       is_nil(System.get_env("WAYLAND_DISPLAY")) and is_nil(System.get_env("DBUS_SESSION_BUS_ADDRESS"))},
      {"DISPLAY is the QA display (#{System.get_env("DISPLAY")})",
       System.get_env("DISPLAY") not in [nil, "", ":0", ":1"]}
    ]

    Enum.each(checks, fn {label, ok?} -> IO.puts(if(ok?, do: "  ok    ", else: "  FAIL  ") <> label) end)
    IO.puts(if Enum.all?(checks, &elem(&1, 1)), do: "isolation: ok", else: "isolation: FAILED")
  end

  defp write_refused?(path) do
    case File.write(path, "probe") do
      :ok ->
        File.rm!(path)
        false

      {:error, _} ->
        true
    end
  end

  defp write_allowed?(path) do
    case File.write(path, "probe") do
      :ok -> File.rm!(path) == :ok
      {:error, _} -> false
    end
  end

  # ── lifecycle and state ───────────────────────────────────────────────────

  @doc "Block until the editor has an active buffer: the UI is up."
  def boot_wait do
    Enum.find_value(1..150, fn _ ->
      (BufferAPI.active() && :ok) || (Process.sleep(100) && nil)
    end) || raise "no active buffer 15s after the port opened"
  end

  @doc """
  Route copy and paste through xclip on the QA display, the path a real
  Linux desktop takes. The test config's file clipboard stays for the spex.
  """
  def use_x_clipboard do
    Application.put_env(:quillex, :clipboard_commands, [])
    System.find_executable("xclip") || raise "no xclip on the sandbox PATH"
  end

  @doc """
  One clean, empty buffer named "untitled", active, with no overlays open.

  Not AppReset.reset!: it empties whichever buffer it keeps, so that buffer
  stays dirty, and keeps the path a Save As gave it (the reseed then deletes
  that file, and the buffer says "deleted on disk"). Here every old buffer is
  discarded and a fresh one takes its place. Raises if that doesn't happen.
  """
  def reset_app do
    # Escape twice, close the tree and project search, default zoom and keys.
    Quillex.TestHelpers.AppReset.reset_layout!()

    {:ok, fresh} = BufferAPI.new()
    discard_all_but(fresh)

    # "untitled" was taken by an old buffer when `fresh` was made.
    fresh =
      if fresh.name == "untitled" do
        fresh
      else
        {:ok, renamed} = BufferAPI.new()
        discard_all_but(renamed)
        renamed
      end

    await_single_clean(fresh)
  end

  defp discard_all_but(keep) do
    for ref <- BufferAPI.list(), ref.uuid != keep.uuid, do: :ok = BufferAPI.close(ref, :discard)
    :ok
  end

  defp await_single_clean(fresh) do
    Enum.find_value(1..50, fn _ ->
      Quillex.Buffer.BufferManager.sync()
      {:ok, snap} = BufferAPI.fetch(fresh)

      with [%{uuid: uuid, dirty?: false, path: nil, name: "untitled"}] <- BufferAPI.list(),
           true <- uuid == fresh.uuid,
           %{uuid: ^uuid} <- BufferAPI.active(),
           [""] <- snap.lines do
        :ok
      else
        _ -> Process.sleep(100) && nil
      end
    end) ||
      raise "reset: wanted one clean empty untitled buffer, have #{inspect(Enum.map(BufferAPI.list(), &{&1.name, &1.dirty?, &1.path}))}"
  end

  @doc "Point the file tree and the VM's cwd back at the fixture root."
  def reset_tree(root) do
    File.cd!(root)
    Quillex.RadixCache.ViewStore.set_file_nav_path(root)
    Quillex.RadixCache.ViewStore.refresh_file_nav()
    Quillex.RadixCache.ViewStore.sync()
  end

  def resize(w, h), do: Quillex.TestHelpers.ViewportResizer.resize(w, h)

  # ── plumbing ──────────────────────────────────────────────────────────────

  defp send_input(event) do
    {:ok, :sent} = Tools.send_input(event)
    :ok
  end
end
