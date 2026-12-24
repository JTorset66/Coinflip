# Coinflip User README

Coinflip is a Windows x64 desktop application for high-volume fair-coin simulation and deviation analysis.

It runs repeated fair-coin experiments, measures how far each sample moves away from the expected 50/50 result, and shows the results in a live distribution plot.

For full operating instructions, see `USER_MANUAL.txt` installed with Coinflip. The installer places readable `.txt` copies of the README, user manual, license, and third-party notices beside the app.

## What Coinflip Measures

For each sample, Coinflip counts heads and compares that count with the expected number of heads:

```text
absolute deviation = |Heads - ExpectedHeads|
```

Example: if a sample contains 1,000 flips, the expected number of heads is 500. If the sample produces 527 heads, the deviation is 27.

## Main Functions

- Run large fair-coin simulation batches.
- Choose how many flips are included in each sample.
- Run multiple worker threads for high-throughput testing.
- Compare strict bit-level simulation with direct binomial sampling.
- Watch progress, throughput, estimated time remaining, and largest deviation seen.
- View a live bell-curve style plot of the deviation distribution.
- Mark and count rare high-deviation events above a chosen threshold.
- Save deviation results to a deviation file.
- Load saved deviation files later and inspect them in the plot view.
- Use a DPI-aware Windows layout that follows the active display scaling setting.
- Use a fixed 9/8 UI boost so a 200% Windows display renders controls and text closer to a 225% scale.
- Open the main window directly maximized to the current Windows monitor work area.
- Fit controls and the graph inside the opening window without scrollbars.
- Change View scale without moving or resizing the current window.
- Resize the main window with fixed-size controls while the graph, run log, and status areas use extra space.
- Maximize to the current Windows monitor work area at any Windows DPI or View scale.
- Press Enter in numeric input boxes to update the related totals/settings without clicking another field.
- Use stable child-window clipping, buffered helper/status/progress/plot surfaces, and redraw-suppressed log appends to reduce flicker.
- Read the progress percentage as high-contrast white text with a black outline.
- Read compact run log entries that keep planned setup separate from final results, with `cf/ms` speed text and named total-cf summaries.
- Save, load, copy, and analyse the current visible Run Log.
- Save or copy Analyse summaries, including repeated-run stability, graph selected/not-selected comparison, and bit-exact vs binomial speed/fit checks.
- Open the installed user manual, README, license, and third-party notices from the Help menu.

## Simulation Modes

### Bit-Exact

Bit-exact mode generates random bits and counts them directly:

- `1 bit = 1 coin flip`
- `1 = heads`
- `0 = tails`

Strictest simulation path. Coinflip can use optimized CPU counting paths when available.

### Binomial

Binomial mode samples the number of heads directly from `Binomial(n, 0.5)`, where `n` is the number of flips per sample.

Produces the same deviation metric and is useful for fast statistical analysis. Several binomial engines are available in the program.

## Output Files

Coinflip suggests an unused filename in Documents. Select `Save output file` and choose the extension before starting. Loading data leaves the output path alone. The next run uses a fresh default name after a successful save.

- **Exact `.cfdata`** is the default. It preserves half-head deviations for odd flip counts. At 350,757 flips, both 175,378 and 175,379 heads are 0.5 from the midpoint.
- **Legacy `.data`** is compatible with earlier versions. It stores the absolute difference from the integer midpoint (rounded down), limited to 65,535. For odd counts or large deviations, reloading a legacy export can give different statistics from the live graph.

Both formats are little-endian. Exact files start with ASCII `CFDATA1` followed by a zero byte and an eight-byte flip count. Each four-byte integer after that holds twice the absolute deviation. Divide by two for heads. Legacy files have no header and contain one unsigned two-byte integer per sample.

Coinflip asks before replacing an existing file. It writes a temporary file in the destination directory and checks its size before replacement. Stopping keeps completed samples. A failed save leaves the destination intact. If the final rename fails, the log gives the recovery path.

## Basic Use

1. Choose the number of flips per sample.
2. Choose the sample count and worker policy. For a fixed 1,024 workers, select `1,024 workers`. Auto uses logical CPUs for Bit-Exact and logical CPUs squared for binomial methods, capped at 4,096.
3. Select Bit-Exact or Binomial. The live graph starts on in all modes. Clear it to skip graph collection.
4. Optionally enable output file saving.
5. Click `Start`.
6. Check Avg and Live in `cf/ms` above the plot. The log also reports samples per second. Binomial speeds express equivalent flips. Standard deviations show two decimal places.
7. Click `Stop` if you want to end the run early.
8. Use `Load data...` to inspect a saved deviation file later.

## Notes

- Coinflip is intended for statistical deviation experiments, performance testing, and comparison of sampling methods.
- The main window follows Windows DPI/display scaling, applies a fixed 9/8 UI boost, and opens directly maximized to the current monitor work area.
- Main-window layout changes use stable child-window clipping, and custom canvases use off-screen buffers to reduce flicker.
- The program does not add startup entries and does not run in the background as a tray application.
- Coinflip does not transfer information to networked systems unless specifically requested by the user or the person operating it.
