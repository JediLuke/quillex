# Smoke test: not a QA shift

This run only checks that cron can start a shift and that the harness works
from inside one. **Do not** read or edit any file in `qa/` except as told
here, do not take any work from STATE.md, CHARTERS.md or BUGS.md, and do not
edit any source file. `qa …` means `bash qa/bin/qa …`.

1. Report whether you have any tools whose names start with `mcp__`. (You
   should have none.)
2. Run `qa status`, then `qa up`. Report the isolation lines it prints.
3. Run `qa reset`, then `qa type 'smoke test'`, then `qa buf`.
4. Run `qa shot smoke`, Read the PNG it prints, and describe what you see in
   one sentence.
5. Run `qa errors`, then `qa down`.

Your final message: the results of steps 1–5, one line each, and nothing
else.
