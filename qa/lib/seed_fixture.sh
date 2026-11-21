#!/usr/bin/env bash
# seed_fixture.sh DIR           — write the QA fixture tree into DIR (which must be empty)
# seed_fixture.sh --hostile DIR — add the hostile entries to an existing fixture
#
# `qa reset`, `qa fresh` and `qa hostile` call this; nothing else should.
# Every file has a job, named beside it, so a shift can pick the one that
# exercises what it is chartering. Content is deterministic: the same seed
# every time, so `qa files` hashes are comparable across shifts.
#
# The hostile entries (an unreadable directory, a FIFO, symlinks including a
# loop and a dangling one) are opt-in, because the file tree is built eagerly
# from the root: one of them can break every file-tree interaction at once.
# A shift adds them on purpose, with `qa hostile`, to charter exactly that.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ "${1:-}" = "--hostile" ]; then
  D="${2:?usage: seed_fixture.sh --hostile DIR}"
  cd "$D"
  # Links: a relative symlink to a file and to a directory, a dangling one,
  # and a loop. The tree, search and save must neither follow them forever
  # nor write through them by surprise.
  mkdir links
  ln -s ../notes.txt links/notes_link.txt
  ln -s ../nested links/nested_link
  ln -s ../does_not_exist.txt links/dangling.txt
  ln -s loop_b links/loop_a
  ln -s loop_a links/loop_b
  ln -s .. links/parent_link                         # a directory cycle through the tree root
  mkdir unreadable_dir
  echo "you should not be able to list this" > unreadable_dir/secret.txt
  chmod 000 unreadable_dir
  mkfifo a_fifo                                      # opening it must not hang the editor
  exit 0
fi

D="${1:?usage: seed_fixture.sh DIR}"
[ -d "$D" ] && [ -z "$(ls -A "$D")" ] || { echo "seed_fixture: $D must be an empty directory" >&2; exit 1; }
cd "$D"

# ── plain text: the everyday documents ─────────────────────────────────────
cat > README.md << 'EOF'
# Fixture project

This directory is the QA loop's sandbox. Everything in it is disposable:
`qa reset` deletes and rewrites it.

## Sections

- Plain text and line-ending edge cases at the top level
- `code/` has one small file per highlighted language
- `search/` is built for project search and replace
- `many/` has enough files to scroll the file tree
EOF

# notes.txt: find/replace material. Case variants, words inside words,
# regex metacharacters, and a word repeated on one line.
cat > notes.txt << 'EOF'
Meeting notes, Tuesday

TODO: email the fox about the foxglove order
todo: water the plants
ToDo: book the room (again)

The quick brown fox jumps over the lazy dog.
The quick brown fox jumps over the lazy dog.
fox fox fox — three on one line
firefox is not a fox

Prices: $5.00, $10, and a.b.c (dots are regex metacharacters)
Paths: lib/app.ex, C:\Users\fox, ~/notes.txt
Brackets: [one] (two) {three} <four>
Stars and pluses: a*b, a+b, a?b, ^start, end$

Last line has no blank line after it.
EOF

: > empty.txt                                        # zero bytes
printf 'first line\nsecond line\nno newline at the end' > no_newline.txt
printf 'windows line one\r\nwindows line two\r\nwindows line three\r\n' > crlf.txt
printf 'mixed: unix\nthen windows\r\nthen unix again\n' > mixed_endings.txt
printf 'def tabbed():\n\tif True:\n\t\treturn 1\n    spaces here\n\t  tab then spaces\n' > tabs.txt
printf 'trailing spaces   \ntrailing tab\t\nclean line\n   \n' > trailing_whitespace.txt

# unicode.txt: every way the caret column can disagree between bytes,
# codepoints, graphemes and rendered width.
cat > unicode.txt << 'EOF'
ascii line for comparison
café naïve résumé (precomposed)
café (e + combining acute: e01)
漢字かなカナ wide CJK characters
emoji: 👍 👍🏽 👨‍👩‍👧 🇳🇿 (ZWJ and flags are one grapheme each)
RTL: שלום עולם and مرحبا بالعالم
zero​width​spaces between these words
tab	separated	values	here
EOF
# Make the combining-accent line genuinely decomposed.
sed -i '3s/.*/cafe\xcc\x81 (e + combining acute: e01)/' unicode.txt

# long_line.txt: a 3000-character line between two short ones.
{
  echo "short line above"
  for i in $(seq 1 300); do printf 'word%04d  ' "$i"; done
  echo
  echo "short line below"
} > long_line.txt

cp "$HERE/../../test/support/spinozas_ethics_p1.txt" spinoza.txt   # long prose

# ── code: one file per highlighted language ────────────────────────────────
mkdir code
cat > code/hello.ex << 'EOF'
defmodule Hello do
  @moduledoc "A greeting."

  def greet(name) when is_binary(name) do
    "Hello, #{name}!"
  end

  def greet(_), do: {:error, :not_a_string}
end
EOF
cat > code/main.py << 'EOF'
def fizzbuzz(n):
    for i in range(1, n + 1):
        if i % 15 == 0:
            print("FizzBuzz")
        elif i % 3 == 0:
            print("Fizz")
        else:
            print(i)
EOF
cat > code/app.js << 'EOF'
const items = [1, 2, 3];
function total(xs) {
  return xs.reduce((a, b) => a + b, 0);
}
console.log(`total: ${total(items)}`);
EOF
cat > code/script.sh << 'EOF'
#!/usr/bin/env bash
set -euo pipefail
for f in *.txt; do
  echo "found $f"
done
EOF
chmod +x code/script.sh
cat > code/data.json << 'EOF'
{"name": "fixture", "tags": ["a", "b"], "nested": {"ok": true, "n": 42}}
EOF
cat > code/main.c << 'EOF'
#include <stdio.h>

int main(void) {
    printf("hello\n");
    return 0;
}
EOF
printf 'all:\n\techo "Makefiles need real tabs"\n' > code/Makefile

# ── search: material for project search and replace ────────────────────────
mkdir -p search/sub
printf 'needle one\nhay\nneedle two\nNEEDLE upper\nneedles plural\n' > search/alpha.txt
printf 'no match in this file\njust hay\n' > search/beta.txt
printf 'needle in a subdirectory\nneedle.needle (dot)\n' > search/sub/gamma.txt
printf 'needle\n' > search/sub/delta.md
for i in $(seq 1 40); do echo "line $i needle"; done > search/many_matches.txt

# ── tree shapes ────────────────────────────────────────────────────────────
mkdir -p nested/a/b/c
echo "four levels down" > nested/a/b/c/deep.txt
echo "one level down" > nested/shallow.txt
mkdir "dir with spaces"
echo "spaces in the path" > "dir with spaces/file with spaces.txt"
mkdir "ünïcödé dir"
echo "unicode path" > "ünïcödé dir/名前.txt"
mkdir empty_dir
echo "a hidden file" > .hidden.txt
mkdir many
for i in $(seq -w 1 60); do echo "file $i" > "many/file_$i.txt"; done

# Same file name in two folders: batch moves into one folder must not let
# one silently overwrite the other.
mkdir -p twins/left twins/right
echo "left twin" > twins/left/same_name.txt
echo "right twin" > twins/right/same_name.txt

# Project search must honour a nested .gitignore (and its excludes file).
mkdir -p ignored_tree/build
printf 'build/\n*.log\n' > ignored_tree/.gitignore
echo "needle inside an ignored dir" > ignored_tree/build/output.txt
echo "needle inside an ignored file" > ignored_tree/debug.log
echo "needle that should be found" > ignored_tree/kept.txt

# ── awkward files ──────────────────────────────────────────────────────────
echo "you should not be able to save over this" > readonly.txt
chmod 444 readonly.txt
printf '\x00\x01\x02\x03binary\xff\xfe\x00 data\n' > binary.bin
printf '\xc3\x28 invalid utf-8 sequence\n' > invalid_utf8.txt
