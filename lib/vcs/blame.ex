defmodule Quillex.VCS.Blame do
  @moduledoc """
  Who last changed each line of a file as it was in one revision.

  `text` and `lines` go together, one for one: the line without its ending, and
  the commit it is from with the path and the line number it had there. `commits`
  has what there is to say about each of those, by id.
  """

  defmodule Commit do
    @moduledoc "One commit, as its author left it."
    @enforce_keys [:id, :short, :author, :authored_at, :subject, :message]
    defstruct [:id, :short, :author, :authored_at, :subject, :message]

    @type t :: %__MODULE__{
            id: String.t(),
            short: String.t(),
            author: String.t(),
            authored_at: DateTime.t(),
            subject: String.t(),
            # All of it, the subject and any trailers with it.
            message: String.t()
          }
  end

  @enforce_keys [:text, :lines, :commits]
  defstruct [:text, :lines, :commits]

  @type line :: %{commit: String.t(), path: binary(), line: pos_integer()}
  @type t :: %__MODULE__{
          text: [binary()],
          lines: [line()],
          commits: %{String.t() => Commit.t()}
        }
end
