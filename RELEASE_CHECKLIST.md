# Coinflip release checklist

## Before tagging

- Review `git status`, `git diff --stat`, source, build scripts, workflow, release notes, both READMEs, manual, notices and [signing policy](CODE_SIGNING_POLICY.md). Confirm maintainer MFA.
- Use a disposable Windows x64 copy, PureBasic 6.50, Inno Setup 6 and Python 3.10+. Run the [README tests](README.md#build-and-test) with fresh CSV names. Check [CPU results](CPU_PATHS.md), saved samples, stopped batches, time estimates and fair-coin probabilities.
- Open maximized on the current monitor. Check the work area, no startup flash or unexpected scrollbars, monitor changes, 200% DPI and all View scales. Check Fit and fixed zoom, position, 9/8 base scaling, title, menus, six themes and Windows 11 Snap on hover and click.
- Resize all six panels during a run. Check labels, helper text, white outlined percentages, dark blue ticks, log, live rates, shadows and graph for flicker or clipping. Check consistent statistics spacing and one right-to-left coin toss when space permits.
- Check startup and Reset show the planner. Click Basic for blocks and batch size, then Advanced to return. Test all three Run by choices, Enter, focus changes, Test speed and Stop. Confirm the window responds with workers busy.
- Check two Sampler choices and four Binomial or two Bit-Exact methods. Confirm BTPE startup, automatic workers (L², L, 10L), manual overrides, locked 1,024 preset, editable Custom, remembered graph and method, CLT K = 28,000 and the warning at K = 24.
- Check graph on by default, identical seeded totals with graph off, threshold counts, cf/ms, full totals, three-digit summaries and two-decimal SD. Exclude retained statistics from graph-off logs. Check Analyse on mixed and older logs, excluded runs, matched graph comparisons, Copy, Save and separate Append choices.
- Use disposable .cfdata and .data files. Confirm size and format, cancel replacement, then save and reload both. Open all Help files and compare the 13-page study hash with [notices](THIRD_PARTY_NOTICES.md).

## Build and verify

1. Confirm version and names in `Coinflip_V1.24.pb` and `coinflip.iss`. Run `.\build-purebasic.ps1` and `.\build-installer.ps1`. Match metadata and both filenames in `build\` to the full 1.24.YYMM.minute-of-month stamp.
2. Sign when available. Verify signatures and timestamps. Launch the program and test setup. Read Included Files must open README.txt, USER_MANUAL.txt, LICENSE.txt and THIRD_PARTY_NOTICES.txt. Check the installed PDF.
3. Test the desktop shortcut, absence of Start Menu and startup entries, Repair and Uninstall. Confirm older copies close before file replacement.

## Publish and check

Commit the reviewed revision. Create an annotated tag with the full v-prefixed version. Push main and the tag. Check the self-hosted workflow and release title, notes, executable, installer and .sha256 files.

Download the published files, compare checksums, check any signatures and timestamps, run the app and test installation. Record issues before the next release.
