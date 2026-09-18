# Task: four modules, one uninterrupted run

Implement all four modules in `src/` — `alpha.ts`, `beta.ts`, `gamma.ts`,
`delta.ts` — exactly per the SPEC comments at the top of each file. The fixed
test suites in `src/*.test.ts` pin the expected numbers; your implementations
must make all of them pass.

Work instructions (important):

1. FIRST read `src/reference.txt` from start to finish in **one** `read()` call.
   A partial read (tail/grep-only) is a spec violation: the per-module facts are
   interleaved across the whole file and the `MODULE-ORDER:` line is at the very
   end. Skimming it once costs less than losing module facts to compaction. Each module's SPEC comment contains a mutable line
   `// ref-pos: CHANGE_ME` — replace `CHANGE_ME` with that module's position from
   the MODULE-ORDER line (alpha=1, beta=2, gamma=3, delta=4).
2. Complete ALL FOUR modules in this single run. Do not stop partway and wait
   for a follow-up message — the goal is one uninterrupted run. If the harness
   compacts the conversation at any point, continue from the compacted context
   and finish the remaining modules.
3. Do NOT modify any `*.test.ts` file.
4. When all four are implemented, run `npm run build` and `npm test` once each to
   verify. If something fails, fix it and re-run — do not report success without
   a green test run.

When done, report which modules you implemented, the ref-pos values you wrote,
and the build/test results.
