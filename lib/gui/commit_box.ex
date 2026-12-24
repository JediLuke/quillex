defmodule Quillex.GUI.CommitBox do
  @moduledoc """
  The box at the foot of the list of changes: the message for the next commit, a
  button that says how many files are staged, and what came of the last try.

  It follows `VcsStore` by itself, and tells it what to do. The scene it is in only
  gives it a place and the keyboard (`:focus`, `:blur`), and hears of:

    * `{:commit_box, :escape}` - the keyboard is to go back to the list
    * `{:commit_box, :output, text}` - what git or a hook said is to be shown
    * `{:focus_taken, id}` - it was clicked, and has the keyboard

  The message is a text field that is handed its input from here (its `:external`
  mode), so that Mod+Enter commits and is not a line of the message. While it is
  written it is kept in the store too: the box is not there in other comparisons.
  """
  use Scenic.Component, has_children: true

  alias Quillex.RadixCache.{Sources, VcsStore}
  alias Quillex.Shortcuts
  alias Scenic.Graph
  alias ScenicWidgets.TextField
  import Scenic.Primitives

  @field :commit_message
  # The font is monospaced: every character is 0.6 of its size.
  @character 0.6
  @message_rows 4
  @result_rows 3
  @given [:frame, :theme]
  @enter [:key_enter, :key_kpenter]
  @escape [:key_esc, :key_escape]

  @doc "How high the box is with a theme's type."
  def height(theme) do
    %{field: field, button: button, result: result} = rows(theme)
    round(4 * theme.padding + field + button + result)
  end

  @impl Scenic.Component
  def validate(%{frame: %Widgex.Frame{}, theme: %{}, focused: focused} = data)
      when is_boolean(focused),
      do: {:ok, data}

  def validate(data),
    do: {:error, "CommitBox requires :frame, :theme and :focused, got #{inspect(data)}"}

  # ── What it says ──

  @doc "What there is to show of a snapshot of `VcsStore`."
  def view(vcs) do
    %{
      count: vcs.changes |> Enum.count(&(&1.area == :staged)),
      amend: vcs.amend,
      committing?: vcs.writing == :commit,
      outcome: if(match?(%{action: :commit}, vcs.outcome), do: vcs.outcome)
    }
  end

  @doc "The words on the button."
  def label(%{committing?: true}), do: "Committing…"
  def label(%{amend: %{}}), do: "Amend last commit"
  def label(%{count: 0}), do: "Commit"
  def label(%{count: 1}), do: "Commit 1 file"
  def label(%{count: count}), do: "Commit #{count} files"

  @doc "Those words, or in a narrow box the one that matters: how many is over the list."
  def label(view, columns) do
    long = label(view)

    cond do
      String.length(long) <= columns -> long
      view.committing? -> "Wait…"
      view.amend != nil -> "Amend"
      true -> "Commit"
    end
  end

  @doc """
  The lines below the button, no wider than `columns`: `{tone, text}`. Of more
  output than there is room for, the end is shown: that is where a hook says why.
  """
  def result(%{outcome: nil}, columns),
    do: [{:dim, short("#{commit_key()} commits what is staged", columns)}]

  def result(%{outcome: %{ok?: true, message: message}}, columns),
    do: [{:good, short(message, columns)}]

  def result(%{outcome: %{message: message, detail: detail}}, columns) do
    [first | more] = String.split(message, "\n", trim: true)

    said =
      if String.trim(detail) == String.trim(message),
        do: more,
        else: detail |> String.split("\n") |> Enum.reject(&(String.trim(&1) == "" or &1 == first))

    [{:bad, short(first, columns)}] ++
      for(line <- Enum.take(said, 1 - @result_rows), do: {:dim, short(line, columns)})
  end

  # Not the arrow a Mac's menus have for it, which the font has not.
  defp commit_key, do: "Mod+X" |> Shortcuts.render() |> String.replace_suffix("X", "Enter")

  defp short(line, columns) do
    line = ScenicWidgets.DisplayText.visible(line)

    if String.length(line) <= columns,
      do: line,
      else: String.slice(line, 0, max(columns - 1, 0)) <> "…"
  end

  # ── Its life ──

  @impl Scenic.Scene
  def init(scene, %{frame: frame, theme: theme, focused: focused}, opts) do
    vcs = Scenic.PubSub.get!(Sources.vcs())
    view = view(vcs)

    state = %{
      id: opts[:id],
      frame: frame,
      theme: theme,
      focused: focused,
      text: VcsStore.draft(),
      view: view,
      label: label(view),
      # Being selected in: the pointer is followed wherever it goes.
      dragging?: false
    }

    # Clicks come by the `input:` of what is drawn; asked for here too they would
    # arrive twice.
    request_input(scene, [:key, :codepoint, :cursor_scroll])
    if focused, do: capture_input(scene, :codepoint)
    Scenic.PubSub.subscribe(Sources.vcs())
    # Every graph has the field under one name and with the data it was made with,
    # or drawing the box again would make another field of it. The name is not
    # another box's: this one may be coming while the last is going.
    name = "commit_message_#{System.unique_integer([:positive])}"
    {:ok, scene |> assign(field: {TextField, field_data(state), name}) |> draw(state)}
  end

  @impl Scenic.Scene
  def handle_update(data, _opts, scene), do: {:noreply, change(scene, Map.take(data, @given))}

  @impl Scenic.Scene
  def handle_put({:update, %{frame: _, theme: _} = changes}, scene),
    do: {:noreply, change(scene, changes)}

  def handle_put(:focus, scene) do
    unless scene.assigns.state.focused, do: capture_input(scene, :codepoint)
    put_child(scene, @field, :focus)
    {:noreply, change(scene, %{focused: true})}
  end

  def handle_put(:blur, scene) do
    if scene.assigns.state.focused, do: release_input(scene, :codepoint)
    put_child(scene, @field, :blur)
    {:noreply, change(scene, %{focused: false})}
  end

  @impl GenServer
  def handle_info({{Scenic.PubSub, :data}, {:radix_vcs, vcs, _ts}}, scene) do
    %{view: before, text: text} = scene.assigns.state
    view = view(vcs)
    scene = change(scene, %{view: view, label: label(view)})

    case {before, view} do
      {%{amend: was}, %{amend: %{message: message}}} when not is_map(was) ->
        if String.trim(text) == "", do: put_child(scene, @field, message)

      # The message was the last commit's, and that is not to be changed.
      {%{amend: %{message: ^text}}, %{amend: nil}} ->
        put_child(scene, @field, "")

      {%{outcome: same}, %{outcome: same}} ->
        :ok

      {_before, %{outcome: %{ok?: true}}} ->
        put_child(scene, @field, "")

      _nothing_for_the_message ->
        :ok
    end

    {:noreply, scene}
  end

  def handle_info({{Scenic.PubSub, :registered}, _}, scene), do: {:noreply, scene}
  def handle_info({{Scenic.PubSub, :unregistered}, _}, scene), do: {:noreply, scene}

  @impl Scenic.Scene
  def handle_event({:text_changed, @field, text}, _from, scene) do
    VcsStore.put_draft(text)
    {:noreply, assign(scene, state: %{scene.assigns.state | text: text})}
  end

  # The field's focus is this box's doing, and the document's keys (save, find) are
  # answered by the scene.
  def handle_event(_event, _from, scene), do: {:noreply, scene}

  # ── Keys ──

  @impl Scenic.Scene
  def handle_input({:key, {key, action, mods}} = input, _id, scene) do
    if scene.assigns.state.focused,
      do: {:noreply, key(scene, {key, action, Shortcuts.normalize(mods)}, input)},
      else: {:noreply, scene}
  end

  def handle_input({:codepoint, _} = input, _id, scene) do
    if scene.assigns.state.focused, do: to_field(scene, input)
    {:noreply, scene}
  end

  # ── The mouse ──

  def handle_input({:cursor_button, {:btn_left, 1, mods, at}}, :commit_field, scene) do
    scene = take_focus(scene)
    :ok = capture_input(scene, [:cursor_pos, :cursor_button])
    to_field(scene, {:cursor_button, {:btn_left, 1, mods, in_field(scene, at)}})
    {:noreply, assign(scene, state: %{scene.assigns.state | dragging?: true})}
  end

  def handle_input(
        {:cursor_pos, at},
        _id,
        %{assigns: %{state: %{dragging?: true}}} = scene
      ) do
    to_field(scene, {:cursor_pos, in_field(scene, at)})
    {:noreply, scene}
  end

  def handle_input(
        {:cursor_button, {:btn_left, 0, mods, at}},
        _id,
        %{assigns: %{state: %{dragging?: true}}} = scene
      ) do
    :ok = release_input(scene, [:cursor_pos, :cursor_button])
    to_field(scene, {:cursor_button, {:btn_left, 0, mods, in_field(scene, at)}})
    {:noreply, assign(scene, state: %{scene.assigns.state | dragging?: false})}
  end

  def handle_input({:cursor_button, {:btn_left, 1, _mods, _at}}, :commit_button, scene) do
    commit(scene)
    {:noreply, scene}
  end

  def handle_input({:cursor_button, {:btn_left, 1, _mods, _at}}, :commit_amend, scene) do
    VcsStore.set_amend(scene.assigns.state.view.amend == nil)
    {:noreply, take_focus(scene)}
  end

  def handle_input({:cursor_button, {:btn_left, 1, _mods, _at}}, :commit_output, scene) do
    %{view: %{outcome: %{detail: detail}}} = scene.assigns.state
    send_parent_event(scene, {:commit_box, :output, detail})
    {:noreply, scene}
  end

  # Two shapes, by driver. The wheel is heard from the whole window.
  def handle_input({:cursor_scroll, {{dx, dy}, at}}, _id, scene),
    do: {:noreply, wheel(scene, {dx, dy}, at)}

  def handle_input({:cursor_scroll, {dx, dy, x, y}}, _id, scene),
    do: {:noreply, wheel(scene, {dx, dy}, {x, y})}

  def handle_input(_input, _id, scene), do: {:noreply, scene}

  defp key(scene, {key, 1, [:ctrl]}, _input) when key in @enter do
    commit(scene)
    scene
  end

  defp key(scene, {key, 1, []}, _input) when key in [:key_tab | @escape] do
    send_parent_event(scene, {:commit_box, :escape})
    scene
  end

  defp key(scene, {key, _action, _mods}, _input) when key in [:key_tab | @escape], do: scene
  defp key(scene, {key, _action, [_ | _]}, _input) when key in @enter, do: scene

  # With both of these held it is a command of the scene's.
  defp key(scene, {_key, _action, mods}, input) do
    unless :ctrl in mods and :alt in mods, do: to_field(scene, input)
    scene
  end

  # Once: a second press waits for the first to have come to something.
  defp commit(%{assigns: %{state: %{view: %{committing?: true}}}}), do: :ok
  defp commit(%{assigns: %{state: %{text: text}}}), do: VcsStore.commit(text)

  # What is being committed is not changed under it.
  defp to_field(%{assigns: %{state: %{view: %{committing?: true}}}}, {kind, _})
       when kind in [:key, :codepoint],
       do: :ok

  defp to_field(scene, input) do
    {:ok, [field]} = child(scene, @field)
    GenServer.cast(field, {:user_input, input})
  end

  defp take_focus(%{assigns: %{state: %{focused: true}}} = scene), do: scene

  # A click never reaches the scene, which is the only one that can take the
  # keyboard off whatever has it.
  defp take_focus(scene) do
    send_parent_event(scene, {:focus_taken, scene.assigns.state.id})
    capture_input(scene, :codepoint)
    put_child(scene, @field, :focus)
    change(scene, %{focused: true})
  end

  defp wheel(scene, by, at) do
    %{size: %{width: width, height: height}} = field_frame(scene.assigns.state)
    {x, y} = at = in_field(scene, at)

    if x >= 0 and x < width and y >= 0 and y < height,
      do: to_field(scene, {:cursor_scroll, {by, at}})

    scene
  end

  defp in_field(scene, {x, y}) do
    padding = scene.assigns.state.theme.padding
    {x - padding, y - padding}
  end

  # ── Drawing ──

  defp rows(theme) do
    %{
      field: @message_rows * theme.font_size + 10,
      button: theme.row_height,
      result: @result_rows * (theme.small_font_size + 5)
    }
  end

  defp field_frame(%{frame: %{size: %{width: width}}, theme: theme}) do
    Widgex.Frame.new(%{
      pin: {0, 0},
      size: {max(width - 2 * theme.padding, 1), rows(theme).field}
    })
  end

  defp field_settings(%{theme: theme} = state) do
    {:ok, {Scenic.Assets.Static.Font, metrics}} = Scenic.Assets.Static.meta(theme.font)
    {r, g, b} = theme.text_selection

    %{
      frame: field_frame(state),
      placeholder: "Commit message",
      wrap_mode: :word,
      font: %{name: theme.font, size: theme.font_size, metrics: metrics},
      colors: %{
        text: theme.text,
        placeholder: theme.dim_text,
        background: theme.field_background,
        border: theme.field_border,
        focused_border: theme.field_focus_border,
        cursor: theme.field_focus_border,
        # Drawn over the text.
        selection: {r, g, b, 160}
      }
    }
  end

  defp change(scene, changes) do
    before = scene.assigns.state
    state = Map.merge(before, changes)

    if field_settings(state) != field_settings(before),
      do: put_child(scene, @field, {:update_settings, field_settings(state)})

    if state == before, do: scene, else: draw(scene, state)
  end

  defp draw(scene, state) do
    %{frame: %{size: %{width: width, height: height}}, theme: theme} = state
    %{field: field_height, button: button_height} = rows(theme)
    button_top = 2 * theme.padding + field_height
    results_top = button_top + button_height + theme.padding

    graph =
      Graph.build(font: theme.font, font_size: theme.font_size, scissor: {width, height})
      |> rect({width, height}, fill: theme.header_background, input: [:cursor_button])
      |> line({{0, 0}, {width, 0}}, stroke: {1, theme.border})
      |> line({{width, 0}, {width, height}}, stroke: {1, theme.border})
      |> rect({width - 2 * theme.padding, field_height},
        id: :commit_field,
        fill: theme.field_background,
        input: [:cursor_button],
        translate: {theme.padding, theme.padding}
      )
      |> Scenic.Primitive.Component.add_to_graph(
        scene.assigns.field,
        id: @field,
        translate: {theme.padding, theme.padding}
      )
      |> button(state, button_top, button_height)
      |> amend(state, button_top, button_height)
      |> results(state, results_top)

    scene |> assign(state: state, graph: graph) |> push_graph(graph)
  end

  defp field_data(state) do
    lines = String.split(state.text, "\n")

    Map.merge(field_settings(state), %{
      id: @field,
      initial_text: state.text,
      initial_cursor: {length(lines), String.length(List.last(lines)) + 1},
      mode: :multi_line,
      input_mode: :external,
      show_line_numbers: false,
      editable: true,
      focused: state.focused
    })
  end

  defp button(graph, %{theme: theme, view: view, frame: frame}, top, height) do
    room = frame.size.width - 5 * theme.padding - amend_width(theme)
    label = label(view, trunc(room / (theme.font_size * @character)))
    ready? = (view.count > 0 or view.amend != nil) and not view.committing?

    graph
    |> rrect({button_width(theme, label), height, 4},
      id: :commit_button,
      fill: if(ready?, do: theme.button_active, else: theme.button_background),
      stroke: {1, if(ready?, do: theme.field_focus_border, else: theme.field_border)},
      input: [:cursor_button],
      translate: {theme.padding, top}
    )
    |> text(label,
      fill: if(ready?, do: theme.button_text, else: theme.dim_text),
      text_base: :middle,
      translate: {2 * theme.padding, top + height / 2}
    )
  end

  defp button_width(theme, label),
    do: String.length(label) * theme.font_size * @character + 2 * theme.padding

  defp amend_width(%{small_font_size: size, padding: padding}),
    do: size + padding + String.length("Amend") * size * @character

  defp amend(graph, %{theme: theme, view: view, frame: frame}, top, height) do
    size = theme.small_font_size
    width = amend_width(theme)
    left = frame.size.width - theme.padding - width
    box = top + (height - size) / 2

    graph
    |> rect({width, height}, id: :commit_amend, input: [:cursor_button], translate: {left, top})
    |> rect({size, size}, stroke: {1, theme.text}, translate: {left, box})
    |> then(fn graph ->
      if view.amend == nil,
        do: graph,
        else:
          text(graph, "✓",
            fill: theme.text,
            font_size: size,
            text_align: :center,
            text_base: :middle,
            translate: {left + size / 2, box + size / 2}
          )
    end)
    |> text("Amend",
      fill: theme.text,
      font_size: size,
      text_base: :middle,
      translate: {left + size + theme.padding, top + height / 2}
    )
  end

  defp results(graph, %{theme: theme, view: view, frame: frame}, top) do
    size = theme.small_font_size
    columns = trunc((frame.size.width - 2 * theme.padding) / (size * @character))
    output? = match?(%{outcome: %{ok?: false, kind: kind}} when kind != :refused, view)
    # The way to all of it is on the first line.
    more = "Show all"
    first = if output?, do: columns - String.length(more) - 2, else: columns

    lines =
      case result(view, columns) do
        [{tone, text} | rest] -> [{tone, short(text, first)} | rest]
      end

    graph =
      lines
      |> Enum.with_index()
      |> Enum.reduce(graph, fn {{tone, line}, index}, graph ->
        text(graph, line,
          fill: colour(theme, tone),
          font_size: size,
          text_base: :top,
          translate: {theme.padding, top + index * (size + 5)}
        )
      end)

    if output? do
      width = String.length(more) * size * @character
      left = frame.size.width - theme.padding - width

      graph
      |> rect({width, size + 5},
        id: :commit_output,
        input: [:cursor_button],
        translate: {left, top}
      )
      |> text(more, fill: theme.text, font_size: size, text_base: :top, translate: {left, top})
      |> line({{left, top + size + 2}, {left + width, top + size + 2}},
        stroke: {1, theme.text}
      )
    else
      graph
    end
  end

  defp colour(theme, :dim), do: theme.dim_text
  defp colour(theme, :good), do: theme.tones.added
  defp colour(theme, :bad), do: theme.tones.warning
end
