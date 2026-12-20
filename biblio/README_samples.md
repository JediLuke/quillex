# Syntax highlighting / folding sample files

Throwaway files for opening in Quillex and eyeballing the highlighter and the
code folding. Nothing imports them, nothing tests them, nothing builds them.

Each one is deliberately built to exercise both features:

- **Highlighting** — comments (line and block), single-line and multi-line
  strings, doc comments, integers, floats, hex/octal/binary literals,
  keywords, and at least one em dash `—` or ellipsis `…` (see the note below).
- **Folding** — real indentation nesting, four or five levels deep in places,
  so `fold to level 1..5` has something to do.

## What lexes what

Quillex picks a lexer by file extension through `Makeup.Registry`
(`lib/utils/highlight.ex`). Two families are in play:

| File | Extension | Lexer |
|---|---|---|
| `sample_elixir.ex` | `.ex` | `Makeup.Lexers.ElixirLexer` (dedicated) |
| `sample_erlang.erl` | `.erl` | `Makeup.Lexers.ErlangLexer` (dedicated) |
| `sample_c.c` | `.c` | syntect — C |
| `sample_lua.lua` | `.lua` | syntect — Lua |
| `sample_python.py` | `.py` | syntect — Python |
| `sample_java.java` | `.java` | syntect — Java |
| `sample_javascript.js` | `.js` | syntect — JavaScript (Babel) |
| `sample_data.json` | `.json` | syntect — JSON |
| `sample_shell.sh` | `.sh` | syntect — Bourne Again Shell (bash) |
| `sample_lisp.lisp` | `.lisp` | syntect — Lisp |
| `sample_lfe_as.lisp` | `.lisp` | syntect — Lisp |
| **`sample_lfe.lfe`** | `.lfe` | **none — no lexer registered** |

The dedicated-vs-syntect split is worth looking at side by side. The Elixir
lexer classifies `@moduledoc` / `@doc` heredocs as the `:doc` class, which
syntect grammars have no equivalent for.

## The LFE gap

`.lfe` has **no registered lexer**, so `sample_lfe.lfe` opens with no
highlighting whatsoever. That is a real gap in the catalogue, not a broken
file. `sample_lfe_as.lisp` is byte-for-byte the same program under a `.lisp`
extension, which syntect's Lisp grammar does highlight — open both to see the
difference.

Folding still works fine in the `.lfe` file, because folding is
indentation-based (`ScenicWidgets.TextField.Folding`) and owes nothing to the
lexer. A neat demonstration that the two features are independent.

Fixing it properly would mean registering `.lfe` against the Lisp grammar, or
finding a real LFE grammar. Worth a look if LFE matters.

## Lisp and folding

Lisp is the interesting folding case in this set. Folds are **indentation**
folds, not paren folds, so a well-formatted Lisp file folds cleanly and a
badly-formatted one barely folds at all. Compare `sample_lisp.lisp` against
what happens if you reflow it onto fewer lines.

## The em dash thing

Several files contain `—` or `…` on purpose. Makeup emits an `:error` token
carrying a **bare codepoint** for a character it cannot lex, and a bare
integer is not chardata — converting it directly raises and takes the whole
lexing task down with it, silently losing highlighting for the entire
document. `Quillex.Highlight.token_text/1` handles it. These files keep that
regression honest.
