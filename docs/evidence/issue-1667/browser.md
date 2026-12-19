# Private C1 browser checks for #1667

The private C1 app and the feed passed the mocked LuCI view suite on
Chromium. The same axe cases required manual review on both builds.
The selected-control background still disappears when the theme omits
its primary color. [#1654](https://github.com/lucas-albers-lz4/fwlive/issues/1654)

## Inputs and replay

The control used the feed at `be49c47c`. The candidate used the 15 files
under `/www/luci-static` extracted from the private app in the
[1-r6 pair](poll.md). The x86 and ARM app APKs and extracted static trees
matched byte for byte. The app APK SHA-256 was
`5bc15e16c6d0f84257126fd98b3f3dcfefedb3594b437f3009ad063cc8fcc062`.

Run from this checkout with an offline npm cache and the Chromium binary
for the locked Playwright. Set `C1_X86_ROOT` and `C1_ARM_ROOT` to the absolute
paths of the extracted app roots.

```bash
set -euo pipefail
diff -r "$C1_X86_ROOT/www/luci-static" "$C1_ARM_ROOT/www/luci-static"
work=$(mktemp -d)
git archive HEAD | tar -x -C "$work"
cd "$work"
npm ci --offline --no-audit --no-fund
FWLIVE_HARNESS_PORT=18764 npm run test:view
assets=openwrt-feed/luci-app-fwlive/htdocs/luci-static
mv "$assets" "$work/feed-luci-static"
cp -R "$C1_X86_ROOT/www/luci-static" "$assets"
FWLIVE_HARNESS_PORT=18765 npm run test:view
```

Both runs used Node `26.15.0`, Playwright `1.65.2`, Chromium
`159.0.8154.6` and axe-core `4.14.1`. The smoke suite exercised the
desktop and 390 px touch viewports, including keyboard and touch
operations, localized names and layout. The mocked translations came
from the checkout, so the runs leave the compiled catalogs, installed
LuCI, guest RPC behavior and other browsers and themes unverified.

The mock loader formerly stripped whole lines containing LuCI `require`
directives. The SDK packs directives and executable code onto the same
line, which caused a syntax error in the mock. The fixture now preserves
the source and supplies dependencies as before. The smoke test inserts
an executable statement after a directive on the same line for both a
module and the view. It fails with the old loader when both statements
are discarded.

## Inspecting the axe results

There were zero automated axe violations in both suite runs. The
`incomplete` counts matched on every view the suite scanned.

| View | Color contrast | Label in Name |
|---|---:|---:|
| Simple desktop, Simple phone, paused and expanded phone | 12 each | 6 each |
| Phone Protocol filter | 11 | 7 |
| No matches | 1 | 2 |
| Detail with Help and filters, desktop and phone | 0 | 0 |

Chromium accessibility snapshots gave `≠` the button name “Exclude
instead,” switching to “Include instead” after inversion. The `×` link
had the name “Remove filter.” The row triangle had “Show full message”
and changed to “Hide full message” when expanded. The visible glyphs
serve as symbols. The computed names describe their actions, so these
Label in Name flags do not identify missing readable names in the tested
states. [W3C guidance on symbolic labels](https://www.w3.org/WAI/WCAG22/Understanding/label-in-name#symbolic-text-characters)

![Single search chip rendered at 390 px in the packaged C1 view](browser-chip-phone.png)

The feed and C1 chip crops matched byte for byte at both widths.
In the light mock palette, calculated glyph contrast was `6.33:1` for
both chip controls and `5.78:1` to `5.83:1` for the expand triangles and
flow arrows. The calculation compares each rendered foreground with
its composited background, including the PASS and DROP row tints. The
sampled glyphs exceed the `3:1` threshold for meaningful visual cues.
A separate keyboard-expanded desktop scan left the full-message text
under manual review on both builds because axe reported overlapping
backgrounds. Contrast for the expanded text remains open in that layout.
[W3C guidance on non-text contrast](https://www.w3.org/WAI/WCAG22/Understanding/non-text-contrast)

To reproduce the manual samples, start `node scripts/serve-view-harness.mjs`
in either replay tree and open `/tests/fixtures/luci-view-harness.html`
in a Playwright page at `1366 × 900` or `390 × 900`. Apply the same
`.fwlive-map` colors as `test:view` using `page.addStyleTag`.

```css
.fwlive-map {
  --text-color-high: #404040;
  --text-color-medium: #808080;
  --background-color-low: #f5f5f5;
}
```

Select Simple, pause, then expand the first row. Inspect `.fwlive-row-expand`
and `.fwlive-flow-arrow`. Collapse the row and enter `no-match-fwlive-axe`
in Quick search to inspect `.fwlive-chip-invert` and `.fwlive-chip-remove`.
Use `locator.ariaSnapshot()` for names and `getComputedStyle` for the
foreground and ancestor backgrounds. On the white canvas, the glyphs
rendered as `#5a5a5a` when rounded to 8-bit sRGB. Use the W3C relative
luminance formula after layering backgrounds from the page to the glyph.

For the selected-control check, set `--primary-color-high` on `.fwlive-map`
to `#1976d2`. Switch Simple to Detail, then Wrap to One line. Read each
button's `aria-pressed` and computed `backgroundColor`. At both widths and
on both builds, the pressed button had the 12% blue tint. Setting the
property to `initial` made all four backgrounds transparent while the
pressed state still followed selection. This reproduces the missing-token
case of #1654. The unsupported `color-mix()` case and full router themes
remain outside this run. Keep the issue and C1 qualification open.
