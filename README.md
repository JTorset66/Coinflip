# Coinflip

Windows x64 · PureBasic 6.50 · [MIT](LICENSE) · John Torset

I started with one question after reading the [350,757 flips study](Bartos-2025-350757-flips.pdf). How often would independent fair flips give a result that far from halfway in one sample?

The researchers counted **175,421 heads** and **178,079 landings on the starting side**. The two counts overlap. Their difference, 2,658, is Coinflip’s original threshold. The distances from halfway are **42.5** and **2,700.5**. Enter 42 or 2,700 to examine them separately. The study found that the starting side tended to repeat, with variation by person. With random starting sides the authors found no evidence of an overall preference for heads or tails.

Coinflip simulates independent 50/50 trials. It measures the absolute distance from halfway in either direction. A probability under this model cannot establish that a coin is fair. See the [manual](USER_MANUAL.txt) for the study, calculations and a worked example.

[Download V1.25.2612.38456 for Windows x64](https://github.com/JTorset66/Coinflip/releases/tag/v1.25.2612.38456) · [Release notes and checksums](RELEASE_NOTES_v1.25.2612.38456.md)

## Run

Press **Start** for the standard run. For one sample, set **Total coin flips** and **Flips per sample** to 350,757. Enter a total or use ÷10 and ×10. Only complete samples count. An edited target stays fixed when workers change. **Duration** accepts seconds through calendar years. **Stop at date and time** starts now and uses the local clock. Click **Basic** for samples per block, blocks per worker and batch size. **Advanced** returns to the planner. **Stop** keeps finished samples.

Choose a **Sampler**, then a **Method**. The table assumes 24 logical processors, 20 blocks per worker and 10,000 samples per block.

| Sampler | Method | Automatic workers | Samples |
| --- | --- | ---: | ---: |
| Binomial | BTPE x64 assembly (default), BTPE exact, BTRD exact, CPython exact, CLT approximation | L² = 576 | 115,200,000 |
| Bit-Exact | xoshiro256++ | L = 24 | 4,800,000 |
| Bit-Exact | Buffered RandomData | 10L = 240 | 48,000,000 |

L is the logical processor count. Manual policies (L, L², 1,024 or Custom) persist across method changes. All are capped at 4,096. **Reset** restores automatic workers, methods and seeding. Each family remembers its method and Live graph choice until Reset or exit.

Binomial draws the heads count directly. Bit-Exact counts individual bits. Auto checks CPU and OS support. The xoshiro256++ method advances the same eight streams with the same final masks across SWAR, POPCNT, AVX with SSSE3, AVX2 and AVX-512 VPOPCNTQ.

In Advanced simulation settings, click **Seed** or **Simulation Seed** beside **Run by**. **Run > Simulation seed** opens the same window. Choose from Auto seed for a fresh value each run, Random seed to generate a visible fixed value, and Manual entry. Press Apply to confirm. All methods, including Buffered RandomData, repeat their own sequence per logical worker with a fixed seed, workload, method, K and worker count. Timed totals and the order of file batches can vary.

### Binomial limits

**BTPE x64 assembly** speeds up random draws and the common triangular region. It shares the acceptance tests with BTPE exact. Both give the same results for the same seed, worker count and fixed workload. BTPE, BTRD and CPython now use separate 52-bit inputs from xoroshiro128++. Seeds from earlier builds give a different sequence for these methods.

A finite random input limits the distances each method can produce. The panel and log flag thresholds above the calculated bound. For 350,757 flips, both BTPE paths can accept 2,658 heads on either side of halfway. With 10,000 flips their limit is 507. The fair-coin probability and average wait describe the mathematical model. A reachable threshold alone tells us little about accuracy that far out.

### CLT accuracy

**K = 32** is the CLT default. Each sample uses K uniform draws. Before rounding, the largest possible distance is √(3K) standard deviations. At 350,757 flips, K = 32 allows a displayed distance of up to 2,901 heads. A distance of 2,658 or more is about 3 trillion times less likely in this model than for a fair coin. Use BTPE or Bit-Exact to study rare events.

At K = 28,000 the estimated probability is about 1% low at this particular threshold. These estimates assume continuous uniforms and nearest-head rounding. [Numerical check](tests/clt_tail.py) · [Timing test](tests/clt_speed.py)

## Display and results

- **View** follows monitor DPI. Fit adapts to the window. Turn it off for fixed zoom. Hover over Maximize or Restore for Windows 11 Snap. **Theme** (Alt+T) offers seven colours, including Amber, and three Windows options. Choose **Mild colours** (default) or **Strong colours** for any fixed colour. Coinflip remembers the strength and disables both choices while a Windows theme is active. **Windows (follow system)** tracks the Windows app mode. **Windows Light** and **Windows Dark** keep the selected brightness. All three follow accent and contrast changes. Press Enter or leave a number field to commit it.
- The wheel scrolls the window. Over the run log, it scrolls the log first and continues with the window at either end. Click a dropdown and then a row to change a selection.
- The app draws the next panel, progress, text or graph image offscreen. During resizing it can reuse the last graph. Worker priority leaves the window and stop clock time to respond. A busy histogram merge defers the live graph refresh. Large CLT runs publish at most one million uniform draws per batch.
- **Live graph** starts on. The previous plot and statistics fade until the first new batch arrives. With it off, the graph stays faded. Workers count distances locally. The graph and statistics update once at completion or Stop. Turn it on again to see the graph in full colour. The curve is a fitted reference. Change the threshold after a run to recount. The log compares one sample and the completed run, including the middle 90% of maxima. Threshold results show the average wait, time to a 50% chance and chance of at least one hit by the displayed average wait. These use the measured rate and the independent fair-coin model.
- **Analyse** snapshots the visible log. Press it again to refresh the open report. It shows the latest complete result, method speeds, matched graph comparisons and recent runs. Tests, failures and unfinished runs are excluded. Log and analysis have separate Copy, Save and Append controls.
- The log preserves full totals even above 64 bits. Compact counts and rates use up to three significant digits and omit trailing decimal zeros. For example, 16,836,336,000,000 becomes 16.8 trillion. **Run size** shows the compact total in coin flips (cf). The graph header and log show the largest distance as a percentage of flips per sample to three decimals. Distances below 1% also include ppm in the log. SD and sigma use two decimals. The graph header uses σ for sigma.
- Average and live rates share one worker snapshot. Live rates smooth readings after 500 ms. The log includes samples/s. Binomial cf/ms is equivalent flips per millisecond.

### Time estimates

**Test speed** measures two seconds with the chosen graph setting and file output off. Matching standard graph-on PureBasic BTPE and xoshiro256++ settings on a Ryzen AI 9 HX 370 start with measured corrections. Other setups learn locally. The clock determines when a timed run ends.

Successful runs of at least 30 seconds, including manual stops, update the average. Each contributes up to five minutes of weight against up to ten minutes of history. The first matching long run started within ten minutes of a test also updates the correction if the sustained/test ratio is 0.5–1.5.

**Compare speeds** lists this PC’s measurements. Filter by source and sort in either direction by cf/ms, samples/s, date and time, method, source, duration, flips per sample, workers, graph or file output. The second line shows the same cf/ms rate in short form, such as **3.03 billion** for 3,029,267,811. The fastest cf/ms across the filtered pages is 100%. Compare matching settings.

Use **×** to remove one row. **Empty list** asks before clearing every page and filter. **Undo** and **Redo** work until you close the window. Changes are saved immediately. The planner keeps its learned estimates and the run log stays intact. A new measurement can add the row again.

Up to 128 sustained profiles and 128 short or test measurements in `%LOCALAPPDATA%\Coinflip\speed-v1.tsv` hold CPU and workload settings, aggregate rates, timestamps and weights. Saved runs use an output-folder fingerprint. Seeds and samples stay out of this file. Close Coinflip and remove the file to clear estimates.

### Output

**.cfcomp** is the default. The panel shows the size **If saved** before you tick **Save sample data**. A ~ marks an estimate. Click the panel for format details and, when saving is on, the folder, file system and safe limit.

Coinflip uses **flips per sample** and run length to estimate whether a single fixed bit width or adaptive blocks will be smaller. Ties favour the fixed stream. With adaptive blocks it compares Rice coding against the bits needed by the largest value in each block and writes the shorter version. The disk check uses the largest possible file, including overhead. A timed run without a forecast uses a full block to choose the method.

For 115,200,000 samples of 350,757 flips a test produced **135,156,576 bytes** with .cfcomp, **230,400,024** with .cf16 and **460,800,016** with .cfdata. All three preserve the absolute distance from halfway, including the half step. They do not record which side led or the order of individual flips. Saving affects what can be checked later. It does not change the calculation.

The Windows build checks the local volume behind the folder, including junctions, and the space available to the current user. It sets aside 5% of capacity, bounded between 64 MiB and 8 GiB. Network shares and unverified file systems are blocked. Existing files stay in place until a complete temporary file passes validation. If renaming fails, check the log for the recovery path.

Coinflip asks before a save of 1 GiB or more, a save above a quarter of the allowance or a timed save of unknown size. The maximum is enforced in complete samples and bytes. Each write of up to 8 MiB rechecks the volume and available space. Other programs can still consume space between checks.

| Little-endian file | Content |
| --- | --- |
| `.cfdata` | ASCII CFDATA1, a zero byte, eight-byte flip count, then four bytes per sample holding twice the absolute distance. Keeps the half step for odd totals. |
| `.cfcomp` | CFRICE1 for adaptive blocks or CFPACK1 for a fixed stream. Older .cfcomp and .cfpack files remain readable. Use .cfdata for older readers. |
| `.cf16` | CFWORD1. One unsigned 16-bit whole distance. A word of 65,535 means the next unsigned 32-bit integer holds the whole distance. |
| `.data` | Direct access. Each pair of bytes holds one unsigned 16-bit distance. No header or compression. |

The three seven-letter signatures CFRICE1, CFPACK1 and CFWORD1 end with a zero byte, followed by unsigned 64-bit counts of flips per sample and samples saved. Add half a head to each whole distance when the flip count is odd.

- **CFPACK1** uses the number of bits needed for half the flips rounded down, at least one bit.
- **CFRICE1** groups up to 1,024 values, with only the last block allowed to be short. Each block starts with a byte. A set high bit means the low seven bits specify the fixed width. Otherwise the byte gives k for Rice coding. Count zero bits up to the next one for the quotient q, then read k remainder bits r. The whole distance is q × 2ᵏ + r. The encoder takes k from the block mean rounded down to a power of two, with k = 0 below two.
- Both bit streams read low bits first. Unused bits at the end of a block or fixed stream are zero. CFWORD1 is binary. At 350,757 flips, the word 42 represents 42.5 heads.

### Reading .data

Use **Load data** to see the graph and statistics. To read a single value, seek to byte offset `2 × (sample number − 1)` and read one unsigned little-endian word. The bytes `2A 00` give 42. The [manual](USER_MANUAL.txt) includes a Python example. Keep the run log for the settings.

For an even number of flips, the stored distance is exact up to 65,535. All outcomes fit through **131,070 flips per sample**. Above the limit, the stored value stays at 65,535. For odd counts the starting point is rounded down before subtraction. Use .cfcomp for the half steps at 350,757 flips.

**Five-billion-year example.** Suppose one billion independent fair-coin samples are drawn each second for five billion years of 365.25 days. At 100 million flips per sample the chance of even one clipped value is about 4.73 × 10⁻¹³. For a probability below one in a trillion, **100,873,860** is the largest even sample size under those assumptions. This is a probability benchmark. It does not change the file format or the run limits.

[The storage test](tests/storage.py) sums both binomial tails starting at 65,536 heads from halfway. For n = 2m flips it starts with weight 1 at the centre and multiplies by (m − d + 1)/(m + d) for each distance d. Dividing the tail weights by the total gives the single-sample probability p. For T independent samples the chance is 1 − (1 − p)ᵀ. The test checks both the stated cutoff and the next even size.

### Single-file limits

- [Windows file limits](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-fsa/4e3695bd-7574-4f24-a223-b4679c065b63) depend on the file system, allocation unit and driver. [Available space](https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-getdiskfreespaceexw) includes the caller’s quota. Coinflip uses conservative bounds and signed 64-bit offsets.
- [Linux ext4](https://docs.kernel.org/filesystems/ext4/blocks.html) allows 16 TiB with 4 KiB blocks and extents. [Btrfs](https://btrfs.readthedocs.io/en/stable/Introduction.html) is limited by Linux to about 8 EiB. [Apple APFS and HFS+](https://developer.apple.com/library/archive/documentation/FileManagement/Conceptual/APFS_Guide/VolumeFormatComparison/VolumeFormatComparison.html) are also about 8 EiB.
- This application uses Win32 and Windows x64 assembly. The file-limit rules recognise these names when exposed by a local driver. A native port would also need native volume checks, including [Apple’s volume maximum](https://developer.apple.com/documentation/foundation/urlresourcekey/volumemaximumfilesizekey). Virtual drives may have less backing space than reported.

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

python -B tests/controls.py
python -B tests/replay.py
python -B tests/tail_support.py
python -B tests/tail_speed.py --runs 5
python -B tests/storage.py
python -B tests/redraw.py
python -B tests/responsiveness.py --compare
python -B tests/clt_tail.py
python -B tests/clt_speed.py
python -B tests/interpretation.py
python -B tests/planner.py
python -B tests/speed_history.py
python -B tests/window.py
python -B tests/wheel.py
python -B tests/regression.py
python -B tests/streams.py
python -B tests/rates.py
python -B tests/cpu_paths.py --repeats 3 --output build/cpu-results.csv
python -B tests/compare_output.py
python -B tests/workers.py --output build/workers.csv
python -B tests/benchmark.py --methods BTPE BTPE-ASM BTRD CPython Bit --repeats 1 --output build/speeds.csv
python -B tests/accuracy.py build/speeds.csv
```

Use fresh CSV names. Accuracy checks compare mean distance, second moment and 3σ and 4σ frequencies. For paired tests against an older 1.25 source, run `python -B tests/compare_methods.py path/to/previous.pb --repeats 4`. This compares seeded histograms and median speeds with the graph on and CLT at K = 32 in both builds. The paired output test compares the same 1,024 workers under two policies. The tail tests use controlled inputs for rare proposals and compare a million seeded draws. They do not measure the frequency of a 2,658-head event. See [CPU paths](CPU_PATHS.md), [worker comparisons](WORKER_TESTS.md) and [V1.13 benchmarks](BENCHMARKS.md).

## Setup and releases

Build scripts stamp `Coinflip_V1.25.pb` and `coinflip.iss` with 1.25.YYMM.minute-of-month. Under `build\`, the program ends in .exe and the installer in _Setup.exe. Use the full version for filenames and the v-prefixed tag.

Save before setup or removal. Setup closes running copies, installs in Program Files\Coinflip and creates a desktop shortcut. It offers the text guides before installation, an optional launch, and Repair or Uninstall from Windows Apps. Help opens the guides, licence, notices and offline paper. No startup, tray or Start Menu entries. Uninstall removes the installed files and shortcut.

The [Windows workflow](.github/workflows/release-self-hosted.yml) supports optional signing. A self-signed test certificate does not establish public trust. See [release checks](RELEASE_CHECKLIST.md), [signing policy](CODE_SIGNING_POLICY.md), [SignPath draft](SIGNPATH_APPLICATION.md), [title bar fix](RELEASE_NOTES_v1.24.2612.35572.md), [V1.24 release notes](RELEASE_NOTES_v1.24.2612.35561.md) and [V1.12 release notes](RELEASE_NOTES_v1.12.2605.14177.md).

Coinflip runs locally. Network transfers require an explicit request by the user, installer or operator. Logs include system details. The Google Noto Emoji icon, generator credits and paper licences are in [third-party notices](THIRD_PARTY_NOTICES.md).
