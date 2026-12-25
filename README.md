# Coinflip

Windows x64 · PureBasic 6.50 · [MIT](LICENSE) · John Torset

I started with one question after reading the [350,757 flips study](Bartos-2025-350757-flips.pdf). How often would independent fair flips give a result that far from halfway in one sample?

The researchers counted **175,421 heads** and **178,079 landings on the starting side**. The two counts overlap. Their difference, 2,658, is Coinflip’s original threshold. The distances from halfway are **42.5** and **2,700.5**. Enter 42 or 2,700 to examine them separately. The study found that the starting side tended to repeat, with variation by person. With random starting sides the authors found no evidence of an overall preference for heads or tails.

Coinflip simulates independent 50/50 trials. It measures the absolute distance from halfway in either direction. A probability under this model cannot establish that a coin is fair. See the [manual](USER_MANUAL.txt) for the study, calculations and a worked example.

## Run

Press **Start** for the standard run. For one sample, set **Total coin flips** and **Flips per sample** to 350,757. Enter a total or use ÷10 and ×10. Only complete samples count. An edited target stays fixed when workers change. **Duration** accepts seconds through calendar years. **Stop at date and time** starts now and uses the local clock. Click **Basic** for samples per block, blocks per worker and batch size. **Advanced** returns to the planner. **Stop** keeps finished samples.

Choose a **Sampler**, then a **Method**. The table assumes 24 logical processors, 20 blocks per worker and 10,000 samples per block.

| Sampler | Method | Automatic workers | Samples |
| --- | --- | ---: | ---: |
| Binomial | BTPE exact (default), BTRD exact, CPython exact, CLT approximation | L² = 576 | 115,200,000 |
| Bit-Exact | xoshiro256++ | L = 24 | 4,800,000 |
| Bit-Exact | Buffered RandomData | 10L = 240 | 48,000,000 |

L is the logical processor count. Manual policies (L, L², 1,024 or Custom) persist across method changes. All are capped at 4,096. **Reset** restores automatic workers, methods and seeding. Each family remembers its method and Live graph choice until Reset or exit.

Binomial draws a heads count. Bit-Exact counts bits. The seeded generator advances eight streams per worker with identical final masks across SWAR, POPCNT, AVX with SSSE3, AVX2 and AVX-512 VPOPCNTQ. Auto checks CPU and OS support. The x64 source uses inline assembly and separates worker generator state by 128 bytes. **Run > Simulation seed** repeats fixed workloads with the same method, K and worker count. Buffered RandomData always uses fresh bits. File batch order and timed totals may vary.

### CLT accuracy

K is the number of uniform draws per sample. Its unrounded limit is √(3K) standard deviations. With 350,757 flips the old K = 24 cannot reach 2,658 heads. **K = 28,000** is the first step of 1,000 with estimated relative error under 1% for that particular two-sided probability. This is a numerical estimate for continuous uniforms and nearest-head rounding. It does not guarantee accuracy elsewhere. BTPE exact is faster here and preferable for rare events. [Numerical check](tests/clt_tail.py) · [Timing test](tests/clt_speed.py)

## Display and results

- **View** follows monitor DPI. Fit adapts to the window. Turn it off for fixed zoom. Hover over Maximize or Restore for Windows 11 Snap. **Theme** (Alt+T) offers six colours. Press Enter or leave a number field to commit it.
- The app draws the next panel, progress, text or graph image offscreen. During resizing it can reuse the last graph. Worker priority leaves the window and stop clock time to respond. A busy histogram merge defers the live graph refresh. Large CLT runs publish at most one million uniform draws per batch.
- **Live graph** starts on. The previous plot and statistics fade until the first new batch arrives. With it off, the labelled previous plot stays visible. The curve is a fitted reference. Change the threshold after a run to recount. The log compares one sample and the completed run, including the middle 90% of maxima and mean waiting time.
- **Analyse** snapshots the visible log. Press it again to refresh the open report. It shows the latest complete result, method speeds, matched graph comparisons and recent runs. Tests, failures and unfinished runs are excluded. Log and analysis have separate Copy, Save and Append controls.
- Counts and rates are whole numbers. The log preserves full totals even above 64 bits. Short counts use up to three digits from thousand (10³) to vigintillion (10⁶³). For example, 16,836,336,000,000 becomes 17 trillion. SD and σ use two decimals. Small percentages include ppm.
- Average and live rates share one worker snapshot. Live rates smooth readings after 500 ms. The log includes samples/s. Binomial cf/ms is equivalent flips per millisecond.

### Time estimates

**Test speed** measures two seconds with the chosen graph setting and file output off. Matching standard graph-on BTPE and xoshiro256++ settings on a Ryzen AI 9 HX 370 start with measured corrections. Other setups learn locally. The clock determines when a timed run ends.

Successful runs of at least 30 seconds, including manual stops, update the average. Each contributes up to five minutes of weight against up to ten minutes of history. The first matching long run started within ten minutes of a test also updates the correction if the sustained/test ratio is 0.5–1.5.

Up to 128 profiles in `%LOCALAPPDATA%\Coinflip\speed-v1.tsv` hold CPU and workload settings, aggregate rates, timestamps and weights. Saved runs use an output-folder fingerprint. Seeds and samples stay out of this file. Close Coinflip and remove the file to clear estimates.

### Output

Save sample data suggests an unused name in Documents. Check the size before starting. Loading data leaves the next output path unchanged. Coinflip confirms replacement and checks a temporary file before renaming it. On rename failure see the log for the recovery path.

| Little-endian file | Content |
| --- | --- |
| `.cfdata` | ASCII CFDATA1, a zero byte, eight-byte flip count, then four bytes per sample holding twice the absolute distance. Keeps the half step for odd totals. |
| `.data` | Legacy unsigned two-byte distances from the floored midpoint. No header. Capped at 65,535. Reloaded statistics may differ. |

## The study and the calculations

- [Bartoš and colleagues (2025), the 350,757 tosses](https://doi.org/10.1080/01621459.2025.2516210). See sections 3.1 and 3.2 or open the [included PDF](Bartos-2025-350757-flips.pdf).
- [Berend and Kontorovich (2013)](https://doi.org/10.1016/j.spl.2013.01.023) explain the average distance from halfway.
- [Majumdar, Pal and Schehr (2020)](https://doi.org/10.1016/j.physrep.2019.10.005) give the rule for the largest result in many independent tries. See section III, equation (6).
- [Gasull, Jolis and Utzet (2015)](https://doi.org/10.1016/j.jmaa.2014.08.025) discuss the approximation used for the opening estimate.
- [Kachitvichyanukul and Schmeiser (1988)](https://doi.org/10.1145/42372.42381) describe the BTPE method.
- [OpenStax, section 4.4](https://openstax.org/books/introductory-statistics/pages/4-4-geometric-distribution) explains waiting for the first hit.

The [manual](USER_MANUAL.txt) walks through a stopped run, from a single sample to the chance of a hit in the whole run. The paper has its own [CC BY 4.0 licence and credits](THIRD_PARTY_NOTICES.md).

## Build and test

Use a local build copy on Windows x64. Put PureBasic 6.50 x64 on PATH. Use the thread-safe runtime, optimization, DPI awareness and no debugger. Setup requires Inno Setup 6. Tests use Python 3.10+ and temporary hidden builds.

```powershell
.\build-purebasic.ps1
.\build-installer.ps1
# Optional signing with a Windows certificate. TimestampUrl is optional.
.\build-installer.ps1 -CertificateThumbprint "<thumbprint>" -TimestampUrl "<URL>"

python -B tests/redraw.py
python -B tests/responsiveness.py --compare
python -B tests/clt_tail.py
python -B tests/clt_speed.py
python -B tests/interpretation.py
python -B tests/planner.py
python -B tests/speed_history.py
python -B tests/window.py
python -B tests/regression.py
python -B tests/streams.py
python -B tests/rates.py
python -B tests/cpu_paths.py --repeats 3 --output build/cpu-results.csv
python -B tests/compare_output.py
python -B tests/workers.py --output build/workers.csv
python -B tests/benchmark.py --methods BTPE BTRD CPython Bit --repeats 1 --output build/speeds.csv
python -B tests/accuracy.py build/speeds.csv
```

Use fresh CSV names. Accuracy checks compare mean distance, second moment and 3σ and 4σ frequencies. CLT is descriptive and much slower at K = 28,000. The paired output test fixes K at 24 for V1.13 compatibility. See [CPU paths](CPU_PATHS.md), [worker comparisons](WORKER_TESTS.md) and [V1.13 benchmarks](BENCHMARKS.md).

## Setup and releases

Build scripts stamp `Coinflip_V1.24.pb` and `coinflip.iss` with 1.24.YYMM.minute-of-month. Under `build\`, the program ends in .exe and the installer in _Setup.exe. Use the full version for filenames and the v-prefixed tag.

Save before setup or removal. Setup closes running copies, installs in Program Files\Coinflip and creates a desktop shortcut. It offers the text guides before installation, an optional launch, and Repair or Uninstall from Windows Apps. Help opens the guides, licence, notices and offline paper. No startup, tray or Start Menu entries. Uninstall removes the installed files and shortcut.

The [Windows workflow](.github/workflows/release-self-hosted.yml) supports optional signing. A self-signed test certificate does not establish public trust. See [release checks](RELEASE_CHECKLIST.md), [signing policy](CODE_SIGNING_POLICY.md), [SignPath draft](SIGNPATH_APPLICATION.md), [title bar fix](RELEASE_NOTES_v1.24.2612.35572.md), [V1.24 release notes](RELEASE_NOTES_v1.24.2612.35561.md) and [V1.12 release notes](RELEASE_NOTES_v1.12.2605.14177.md).

Coinflip runs locally. Network transfers require an explicit request by the user, installer or operator. Logs include system details. The Google Noto Emoji icon, generator credits and paper licences are in [third-party notices](THIRD_PARTY_NOTICES.md).
