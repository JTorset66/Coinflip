# Coinflip

Coinflip is a Windows x64 PureBasic desktop application for high-volume fair-coin simulation, deviation analysis, and throughput benchmarking.

For detailed operating instructions, controls, file behaviours, analysis reports, graph benchmarking, and troubleshooting, see [`USER_MANUAL.txt`](USER_MANUAL.txt).

For each sample, Coinflip runs a fair-coin experiment and records the absolute deviation from the expected 50/50 result:

```text
|Heads - ExpectedHeads|
```

It can run strict bit-level simulations, sample directly from a binomial distribution, save raw deviation data, and plot live or loaded results against a bell curve.

## What It Does

For each sample:

- `1 bit = 1 coin flip`
- `1 = heads`, `0 = tails`
- Coinflip computes the absolute deviation from the expected number of heads

The default workload is **350,757 flips per sample**, and the value can be changed in the GUI.

## Features

- Windows x64 PureBasic GUI
- Multithreaded worker model with 128-byte spacing between adjacent workers in each random generator array
- Automatic workers by sampler, with explicit logical CPU, squared, custom and 1,024-worker choices
- Bit-Exact with xoshiro256++ generation and counting in the same loop, plus the buffered RandomData option
- Binomial mode: sample heads from `Binomial(n, 0.5)` and compute the same deviation metric
- Multiple binomial engines:
  - BTPE exact
  - BTRD exact
  - CLT K approximation
  - CPython-style exact path
- Automatic or forced CPU kernel selection for bit-exact mode
- Optional buffered output to exact `.cfdata` or legacy `.data` files
- Live bell-curve plot with threshold markers
- Loading of saved deviation files back into the plot view
- Run Log save/load/copy tools with separate persistent append setting
- Analyse window for visible-log summaries, model comparison, speed/fit checks, and graph selected/not-selected comparisons
- Analysis save/copy tools with a separate persistent append setting
- Help menu entries that open the installed user manual, README, license, and third-party notices as readable `.txt` files
- DPI-aware Windows layout that follows the active Windows display scaling setting
- Fixed 9/8 UI boost so a 200% Windows display renders controls and text closer to a 225% scale
- Startup opens directly maximized to the current Windows monitor work area
- Normal-window layout is based on the boosted DPI-aware `1200x760` layout, clamped to the available work area
- Fixed-size controls while resizing, with extra window space given to the graph, run log, and status areas
- Windows-controlled maximize behavior: the maximum window size follows the current monitor work area at any Windows DPI or View scale
- Numeric input boxes update when the user presses Enter or leaves the field
- Stable child-window clipping, redraw-batched control state changes, buffered helper text fields, buffered live-status/progress/plot canvases, and redraw-suppressed log appends to reduce flicker
- High-contrast progress percentage text drawn in white with a black outline
- Compact run log entries that keep planned setup separate from final results, with `cf/ms` speed text and named total-cf summaries

## Named Number Scale

The derived-values panel and run log keep the full counts and provide a shorter whole-number summary. The summary uses the smallest unit that keeps the rounded number within three digits. For example, `1,683,633,600,000` becomes `2 trillion` and `16,836,336,000,000` becomes `17 trillion`. The log shows the full `cf/ms` and applies the same rule to the speed summary.

| Power of 10 | Zeros | Name |
| ----------: | ----: | ---- |
| `10^3` | 3 | thousand |
| `10^6` | 6 | million |
| `10^9` | 9 | billion |
| `10^12` | 12 | trillion |
| `10^15` | 15 | quadrillion |
| `10^18` | 18 | quintillion |
| `10^21` | 21 | sextillion |
| `10^24` | 24 | septillion |
| `10^27` | 27 | octillion |
| `10^30` | 30 | nonillion |
| `10^33` | 33 | decillion |
| `10^36` | 36 | undecillion |
| `10^39` | 39 | duodecillion |
| `10^42` | 42 | tredecillion |
| `10^45` | 45 | quattuordecillion |
| `10^48` | 48 | quindecillion |
| `10^51` | 51 | sexdecillion |
| `10^54` | 54 | septendecillion |
| `10^57` | 57 | octodecillion |
| `10^60` | 60 | novemdecillion |
| `10^63` | 63 | vigintillion |

## Verification

See the [V1.17 graph tests and earlier CPU checks](CPU_PATHS.md), the [V1.14 performance and accuracy checks](WORKER_TESTS.md) and the [earlier V1.13 results](BENCHMARKS.md).

Run from the project folder on Windows with Python 3.10 or later and the PureBasic x64 compiler on PATH. The tests use temporary builds. The accuracy benchmark uses the standard workload and automatic workers. It explicitly enables graph collection for all methods so it can check their histograms. Choose a fresh CSV filename for each invocation.

```powershell
python -B tests/regression.py
python -B tests/streams.py
python -B tests/rates.py
python -B tests/cpu_paths.py --repeats 3 --output build/cpu-results.csv
python -B tests/compare_output.py
python -B tests/workers.py --output build/workers.csv
python -B tests/benchmark.py --baseline Coinflip_V1.13.pb --output build/speeds.csv
python -B tests/benchmark.py --methods Bit --repeats 1 --output build/bits.csv
python -B tests/accuracy.py build/speeds.csv build/bits.csv
```

The rate test checks the actual header text and progress log against worker counts and high-resolution timestamps. It covers both graph settings in BTPE, plus seeded and buffered Bit-Exact.

The worker test compares V1.13 and V1.14 with the graph on and off at 1,024, 2,048 and 4,096 workers. V1.14 uses the preset for 1,024. The standard benchmark accepts an optional `--baseline` path to the V1.13 source. It times worker execution with a high-resolution clock and alternates version order. The accuracy check compares the mean absolute deviation, second moment and three- and four-sigma frequencies against binomial probabilities. The CLT comparison is descriptive because it is an approximation.

## CPU Paths

**Live graph** starts on for all modes. Each family remembers your choice until Reset or exit. With the graph off, the chart identifies the example, file or last graphed run still on screen. The teal curve is a fitted normal reference for absolute deviations. The statistics use the observed samples.

**Automatic by sampler** selects one worker per logical CPU for both Bit-Exact modes and the square of the logical CPU count for binomial methods, capped at 4,096. Manual choices survive mode changes. Reset restores Auto. A 24-logical-CPU system runs 4,800,000 Bit-Exact or 115,200,000 binomial samples at the standard 10,000 samples per block and 20 blocks per worker.

**Run > Simulation seed** sets a repeatable seed for xoshiro256++ and binomial runs. Type `auto` to resume fresh seeds. Keep the sampler, workload and worker count fixed to repeat a result. Saved batches can arrive in a different order. The older buffered generator always chooses fresh random data.

The new Bit-Exact implementation assigns eight streams to each worker. Every CPU path advances all eight streams and applies the same final mask. Automatic kernel selection checks CPU features and operating system support before using the highest supported level.

The available paths are

- portable scalar popcount fallback
- scalar POPCNT
- AVX with SSSE3 or AVX2 popcount emulation
- AVX-512 VPOPCNTQ when supported by both CPU and OS

The source uses inline x86-64 assembly for CPU feature detection and optimized paths, so it is not intended for non-x86-64 targets.

## Reading the rates

The status line shows the full average and live rates in `cf/ms` from the same snapshot as the progress bar. The average covers the entire run. The live value smooths recent batches. Rates appear after 500 ms of worker time or when the run finishes. The log also gives samples per second. For Binomial, `cf/ms` expresses the equivalent number of flips represented by the head counts sampled.

## Output Format

Coinflip suggests an unused filename in Documents. Select `Save output file` and choose the extension before starting. Loading data leaves the output path alone. The next run uses a fresh default name after a successful save.

- **Exact `.cfdata`** is the default. It preserves half-head deviations for odd flip counts. At 350,757 flips, both 175,378 and 175,379 heads are 0.5 from the midpoint.
- **Legacy `.data`** is compatible with earlier versions. It stores the absolute difference from the integer midpoint (rounded down), limited to 65,535. For odd counts or large deviations, reloading a legacy export can give different statistics from the live graph.

Standard deviations and sigma multiples show two decimal places. Counts and rates display as whole numbers. The maximum deviation is floored after taking the absolute distance from the true midpoint. Calculations and exact files retain half-steps. Sub-percent deviations also show parts per million.

Both formats are little-endian. Exact files start with ASCII `CFDATA1` followed by a zero byte and an eight-byte flip count. Each four-byte integer after that holds twice the absolute deviation. Divide by two for heads. Legacy files have no header and contain one unsigned two-byte integer per sample.

Coinflip asks before replacing an existing file. It writes a temporary file in the destination directory and checks its size before replacement. Stopping keeps completed samples. A failed save leaves the destination intact. If the final rename fails, the log gives the recovery path.

## Versioning

The current source file is `Coinflip_V1.18.pb`, while build scripts stamp a full build version into metadata and generated artifact filenames:

```text
1.18.YYMM.minute-of-month
```

For example, a May 2026 build may produce artifacts such as `Coinflip_V1.18.2605.01042.exe` and `Coinflip_V1.18.2605.01042_Setup.exe`.

## Build Requirements

- Windows x64 target
- PureBasic 6.50 x64
- PureBasic Thread Safe runtime enabled
- Inno Setup 6 for installer builds
- Recommended: compile without the debugger for performance testing

## Build Commands

Build the app:

```powershell
.\build-purebasic.ps1
```

Output executable:

```text
build\Coinflip_V1.18.YYMM.minute-of-month.exe
```

Build the installer:

```powershell
.\build-installer.ps1
```

The installer build creates:

```text
build\Coinflip_V1.18.YYMM.minute-of-month_Setup.exe
```

To sign the EXE and installer with a code-signing certificate already installed in the Windows certificate store:

```powershell
.\build-installer.ps1 -CertificateThumbprint "<YOUR_CERT_THUMBPRINT>"
```

To add RFC 3161 timestamping:

```powershell
.\build-installer.ps1 -CertificateThumbprint "<YOUR_CERT_THUMBPRINT>" -TimestampUrl "<YOUR_TIMESTAMP_URL>"
```

## Installer Behavior

The installer:

- installs into `Program Files\Coinflip`
- creates a desktop shortcut automatically
- does not create Start Menu shortcuts
- includes readable `.txt` copies of the README, user manual, license, and third-party notices
- provides installer buttons to read those included files before installation in the user's chosen text editor
- provides Help menu entries for the installed user manual, README, license, and third-party notices
- closes a running Coinflip process before install, repair, reinstall, or uninstall file operations
- offers to launch Coinflip after installation
- supports repair and uninstall from Windows Apps/Programs maintenance
- does not add startup entries
- does not use tray behavior
- removes installed files and the desktop shortcut during uninstall

## Smart App Control

Windows Smart App Control requires an RSA-based code-signing certificate from a trusted provider, or Microsoft Trusted Signing. A self-signed or internal test certificate can produce a digital signature, but Smart App Control will not trust it.

## Releases

Tagged releases and release artifact filenames should use the full stamped version number, for example `v1.18.2605.01042`.

Previous public release notes

- [`RELEASE_NOTES_v1.12.2605.14177.md`](RELEASE_NOTES_v1.12.2605.14177.md)

The repository includes a self-hosted GitHub Actions workflow at [`.github/workflows/release-self-hosted.yml`](.github/workflows/release-self-hosted.yml) for controlled Windows builds with PureBasic and Inno Setup installed. The workflow can optionally sign artifacts when a trusted certificate thumbprint is provided through repository secrets.

Release steps are summarized in [`RELEASE_CHECKLIST.md`](RELEASE_CHECKLIST.md).

## Code Signing Policy

The code-signing and release-signing rules are documented in [`CODE_SIGNING_POLICY.md`](CODE_SIGNING_POLICY.md).

For SignPath Foundation onboarding preparation, see [`SIGNPATH_APPLICATION.md`](SIGNPATH_APPLICATION.md).

## Privacy

Coinflip does not transfer information to other networked systems unless specifically requested by the user or the person installing or operating it.

## How To Use

1. Run Coinflip.
2. Choose the flips per sample, samples per block, blocks per worker, sampler and worker policy.
3. If using binomial mode, choose the binomial method.
4. Optionally enable file output.
5. Start the run.
6. Watch progress, throughput in `cf/ms`, total coin flips, sigma-scaled maxima, and the live plot. The window follows Windows display scaling, applies a fixed 9/8 UI boost, opens directly maximized to the current Windows work area, and keeps controls at their selected View scale while the graph, run log, and status areas use extra window space.
7. Load saved deviation files later for plot analysis if needed.

## Repository Contents

```text
Coinflip_V1.18.pb
Coinflip_V1.15.pb (previous Bit-Exact kernel)
Coinflip_V1.14.pb (buffered comparison baseline)
Coinflip_V1.13.pb (worker benchmark baseline)
CPU_PATHS.md
Coinflip_V1.12.pb (historical baseline)
WORKER_TESTS.md
BENCHMARKS.md
tests/
Coinflip.code-workspace
coinflip.iss
.github/workflows/release-self-hosted.yml
build-purebasic.ps1
build-installer.ps1
installer-wizard-image.bmp
installer-wizard-small.bmp
Noto_Emoji_Coin.ico
Noto_Emoji_Coin.png
README.md
INSTALLER_README.md
USER_MANUAL.txt
THIRD_PARTY_NOTICES.md
CODE_SIGNING_POLICY.md
RELEASE_CHECKLIST.md
RELEASE_NOTES_v1.12.2605.14177.md
SIGNPATH_APPLICATION.md
LICENSE
```

## Intended Use

Coinflip is intended for:

- statistical deviation experiments
- throughput and kernel benchmarking
- large-run randomness studies at the deviation level
- comparing exact bit simulation with direct binomial sampling

## Third-Party Credits

The Coinflip application icon uses the Noto Emoji coin image by Google, distributed under the Apache License 2.0. See [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) for source and license details.

## License

Coinflip is licensed under the MIT License. See [LICENSE](LICENSE) for the full license text.

## Author

John Torset
