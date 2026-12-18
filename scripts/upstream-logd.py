#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Specialize a staged LuCI tree for logd. Never edit the feed sources."""

from pathlib import Path
import re
import sys


class Source:
    """Address original lines by unique text, retaining their indices for gettext."""

    def __init__(self, path):
        self.path = path
        self.lines = path.read_text().splitlines(keepends=True)
        self.output = self.lines.copy()

    def index(self, text):
        hits = [i for i, line in enumerate(self.lines) if text in line]
        if len(hits) != 1:
            sys.exit(f"{self.path}: expected one {text!r}, found {len(hits)}")
        return hits[0]

    def edit(self, text, new=None):
        i = self.index(text)
        self.output[i] = self.output[i].replace(text, new) if new is not None else ""

    def span(self, start, end, replacement=""):
        """Replace full lines, including start and excluding end."""
        i, j = self.index(start), self.index(end)
        if i >= j or self.lines[i:j] != self.output[i:j]:
            sys.exit(f"{self.path}: invalid or overlapping block {start!r}")
        self.output[i:j] = [replacement] + [""] * (j - i - 1)

    def save(self):
        self.path.write_text("".join(self.output))


def rpcd(lib):
    plugin = Source(lib / "rpcd/fwlive")
    plugin.edit("# Older package builds retain")
    plugin.edit("LEGACY_POLL_SERIES=")
    plugin.edit('[ -z "$LEGACY_POLL_SERIES" ] && ', '')
    plugin.span("read_poll_source() {", "fetch_firewall_logs() {",
                'read_poll_source() {\n\tubus -t 5 call log read "{\\"lines\\":$1,\\"stream\\":false}"\n}\n\n')
    plugin.edit('poll_source="${2:-logd}"')
    plugin.span('_read_status=0', '# Do not record ~0 ms',
                '\tif ! raw=$(read_poll_source "$lines"); then\n')
    plugin.span("_file_snapshot=''", 'end_cs=$(fwlive_adaptive_clock_cs)')
    plugin.edit('"$_filter_ok" "$_file_byte_limited" "$_file_snapshot"', '"$_filter_ok"')
    plugin.span('if (check[0] == "log" && ARGV[0])', '\t\t\t\texit(2);')
    plugin.span("' \"$LEGACY_POLL_SERIES\"", 'if [ "$_poll_auth_status" -ne 0 ]',
                "\t' 2>/dev/null) || _poll_auth_status=$?\n")
    plugin.save()

    reply = Source(lib / "fwlive-adaptive-cap.sh")
    reply.edit("success_flag file_byte_limited", "success_flag")
    reply.span('if [ "$_success" = 1 ] && [ "${7:-0}"', '\t\tif [ "$_success" = 1 ]; then',
               '\tif [ "$_adapt" = 1 ]; then\n')
    reply.save()


def buffer(path):
    js = Source(path)
    js.span("// Legacy file IDs", "/* A row can sort earlier")
    js.edit("const groupOrder =")
    js.edit("let nextGroupOrder =")
    js.edit("const highWaterByGeneration =")
    js.edit("!filePosition(normalized[i]) && existingKeys", "existingKeys")
    js.span("const position = filePosition(entries[i])", "const row = normalized[i];",
            "\t\t}\n\t}\n\tfor (i = 0; i < normalized.length; i++) {\n")
    js.span("const previous = byId.get(key)", "/* Previously observed lookback",
            "\t\tconst previous = byId.get(key);\n")
    js.span(" * unused slot, but cannot displace", "if (!historyKeys.has(key))",
            "\t\t * unused slot, but cannot displace a retained row or current arrival. */\n"
            "\t\tif (!previous && (row._previouslyObserved === true || i < lastLogdOverlap)) {\n")
    js.span("byId.set(key, row);", "/* Retention priority", "\t\tbyId.set(key, row);\n\t}\n\n")
    js.span("const retained = new Set(primary.concat(fill))", "* Apply a poll batch", """\treturn fill.concat(primary).sort(function (a, b) {
        const ta = a._pollTimeMs ?? (a.timestamp || 0) * 1000;
        const tb = b._pollTimeMs ?? (b.timestamp || 0) * 1000;
        if (ta !== tb) return ta - tb;
        return (a.log_id || 0) - (b.log_id || 0);
    });
}

/**
""".replace("    ", "\t"))
    js.save()


def view(path):
    js = Source(path)
    js.span("/* Observed configured-file", "pauseBufferLoading: false")
    js.edit("serverFileByteLimited: false")
    js.edit("raw, fileLookbackRows, mergePausedRows", "raw, mergePausedRows")
    js.span("const fileMatch =", "if (seen.has(clearKey))",
            "\t\t\tconst clearKey = JSON.stringify([row.id, raw[i].time, row.message]);\n")
    js.edit("if (isFileRow) privateProperties")
    js.edit("if (isLookback) privateProperties")
    js.span("/* File metadata", "/* Keep RPC timing")
    js.edit("this.serverFileByteLimited = false;")
    js.edit("this.serverFileByteLimited = reply.")
    js.span("/* A same-inode", "typeof reply.effective_limit ===", "\t\tif (\n\t\t\tthis.serverAdaptive === 1 &&\n")
    js.edit("\t\t\tfileLookbackRows,")
    js.span("/* Each backend gets", "rememberSessionEvent(key) {", """\trememberRecentEntryKeys(keys) {
        if (!keys.size) return;
        if (!this.recentEntryKeys) this.recentEntryKeys = new Set();
        const cap = Math.max(this.rowLimit * 2, constants.FETCH_LINES_MAX);
        for (const key of keys) {
            this.recentEntryKeys.delete(key);
            this.recentEntryKeys.add(key);
        }
        while (this.recentEntryKeys.size > cap)
            this.recentEntryKeys.delete(this.recentEntryKeys.values().next().value);
    },

""".replace("    ", "\t"))
    js.edit("this.serverFileByteLimited || (this.diagnosticMode && this.serverTruncated)",
            "this.diagnosticMode && this.serverTruncated")
    js.span("if (this.serverFileByteLimited)", "if (this.serverShed && this.serverShed.limit)")
    js.span("this.serverTruncated &&", "_('Server limited fetch: this poll",
            "\t\t\tthis.serverTruncated\n\t\t)\n\t\t\tparts.push(\n")
    js.edit("stored || this.serverFileByteLimited", "stored")
    js.span("/* Preserve earlier suppression", "const add = (key) => {",
            "\t\tconst history = new Set();\n")
    js.edit("const history = histories[")
    js.span("for (const history of histories)", "this.clearedEntryKeys = new Set([...histories",
            "\t\twhile (history.size > cap) history.delete(history.values().next().value);\n")
    js.edit("new Set([...histories[0], ...histories[1]])", "history")
    js.save()
    return js


def template(path, js):
    # Keep the checked-in ordering and multiline strings. Only the view moves.
    numbers = {}
    n = 0
    for old, line in enumerate(js.output, 1):
        if line == js.lines[old - 1]:
            numbers[old] = n + 1
        if line:
            n += line.count("\n")

    ref = re.compile(r"(/view/status/fwlive\.js:)(\d+)")
    blocks = path.read_text().split("\n\n")
    dropped = [block for block in blocks if '"Configured System Log file exceeded' in block]
    if (len(dropped) != 1 or len(ref.findall(dropped[0])) != 1
            or len(dropped[0].splitlines()[0].split()) != 2):
        sys.exit("expected a single configured-file warning in the template")
    blocks.remove(dropped[0])
    def remap(match):
        old = int(match[2])
        if old not in numbers:
            sys.exit(f"translation at view line {old} was changed or dropped")
        return match[1] + str(numbers[old])

    path.write_text(ref.sub(remap, "\n\n".join(blocks)))


def main(root):
    resources = root / "htdocs/luci-static/resources"
    rpcd(root / "root/usr/libexec")
    # Keep the guarded collector substitution aligned with read_poll_source.
    prepare = root / "current/prepare.sh"
    if prepare.exists():
        hook = Source(prepare)
        hook.edit(r"\t\tubus -t 5 call log read", r"\tubus -t 5 call log read")
        hook.edit(r'lines\\\":$3', r'lines\\\":$1')
        hook.edit(r'collector \"$$\" \"$3\"', r'collector \"$$\" \"$1\"')
        hook.save()
    buffer(resources / "fwlive/buffer.js")
    js = view(resources / "view/status/fwlive.js")
    template(root / "po/templates/luci-app-fwlive.pot", js)
    forbidden = re.compile(
        r"LEGACY_POLL_SERIES|poll-legacy|file_snapshot|file_byte_limited|log:file:|"
        r"filePosition|observeFile|serverFileByteLimited|_fileLookback|_fileIncarnation"
    )
    for tree in (resources, root / "root/usr/libexec"):
        for path in tree.rglob("*"):
            if path.is_file() and forbidden.search(path.read_text()):
                sys.exit(f"{path}: unexpected file polling code in logd export")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
