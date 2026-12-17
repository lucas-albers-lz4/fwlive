# Poll guard and worker argument contracts

This experiment compares the two direct ucode `execl` sites in `guard.c`
with the built-in `ARGV` arity comparisons and indexed reads in the two
installed-path worker sources. Clang resolves the C string macros. The
pinned ucode extractor locates the worker expressions. The check uses
worker paths to match arguments on both sides of each launch.

The inventory recognizes the shipped expression forms, including their
site counts. A new call to the direct ucode launcher, a changed worker
path, an argument in another position, or an added worker argument read
changes the inventory. Installed tests exercise which branch executes,
launch behavior, input transfer and bounds. Indirect call targets and
shell handoffs are candidates for separate analysis.

## Run with the pinned ucode database

Use the verified `producer-run` from the
[ucode CodeQL source scan](../../../docs/developer/build-and-test.md#ucode-codeql-checks).
The database should be from the same Git revision as the guard source.
Start in the repository root with Clang on `PATH` and set `scan` to the
output directory of that source scan.

```sh
producer="$scan/producer-run"
codeql="$scan/cli/codeql/codeql"
experiment=experiments/ucode-rpcd-poll/static-handoff
work=$(mktemp -d)
cp tests/codeql-ucode/{qlpack.yml,codeql-pack.lock.yml,RpcSourceShapes.qll,SourceLiterals.qll} "$work/"
cp "$experiment/PollArgv.ql" "$work/"
"$codeql" query run "$work/PollArgv.ql" --database="$producer/database" \
  --additional-packs="$producer/bundle/ql/lib" \
  --common-caches="$producer/cache/queries" \
  --compilation-cache="$work/compiled" --no-default-compilation-cache \
  --threads=1 --ram=2048 --warnings=error --output="$work/argv.bqrs"
"$codeql" bqrs decode --format=json "$work/argv.bqrs" > "$work/argv.json"
python3 "$experiment/check.py" "$work/argv.json"
```

The expected result is two direct C launches and seven worker argument
sites. `--guard` accepts a separate compiler input for testing. A guard
copy with `FILTER, lines, argv[3]` in place of `FILTER, lines, argv[4]`
should fail, as should an input that uses a different worker path.
