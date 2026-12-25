# Coinflip V1.13 speed and accuracy

**24 December 2026** · Windows 11 x64 · AMD Ryzen AI 9 HX 370 · PureBasic 6.50 x64

BTPE was fastest and passed all four statistical checks. Use Bit-Exact for individual bits and an exact method for rare events.

## Workload

576 workers (24²) × 20 blocks × 10,000 samples = **115,200,000 samples**. Each represents 350,757 flips, giving **40,407,206,400,000 flips** per run. Binomial draws counts. Bit-Exact generates bits.

Graph on, threshold 2,658, batch 512, file off, CLT K = 24. Identical optimized, thread-safe, DPI-aware builds. Each hidden process timed only worker release through last completion with a high-resolution counter.

## Elapsed time

V1.12.2605.14177 (`fc7191a`) and local V1.13.2612.34375. Median seconds (observed range).

| Method | Runs per version | V1.12 seconds | V1.13 seconds | V1.13 faster in |
| --- | ---: | ---: | ---: | ---: |
| BTPE, default | 12 | 1.645 (1.089–1.977) | **1.071 (1.035–1.107)** | 11 of 12 |
| CPython-style | 3 | 1.229 (1.177–1.727) | 1.159 (1.158–1.216) | 3 of 3 |
| BTRD | 3 | 1.273 (1.150–1.758) | 1.237 (1.154–1.269) | 2 of 3 |
| CLT, approximate | 3 | 4.907 (4.730–5.291) | 3.533 (3.495–3.548) | 3 of 3 |
| Bit-exact, auto | 1 | 94.530 | 93.162 | 1 of 1 |

BTPE took **34.9% less time** at **107.6 million samples/s**. Variation in three pairs prompted nine more with fresh seeds. Version order alternated and binomial pairs shared worker seeds. One Bit-Exact pair with different inputs cannot establish a sustained gain. Scheduling, power and other activity affect timings.

## V1.13 accuracy

D = |heads − 175,378.5|. E[D²] = n/4 = 87,689.25. The 3σ and 4σ columns start at 888.5 and 1,184.5 heads, independently of the graph threshold.

| Method | Mean D, heads | Mean D² | ≥3 sigma per million | ≥4 sigma per million |
| --- | ---: | ---: | ---: | ---: |
| Fair-coin reference | **236.2727** | **87,689.25** | **2,710.87** | **63.79** |
| BTPE | 236.2776 | 87,694.06 | 2,711.45 | 63.81 |
| CPython-style | 236.2615 | 87,682.35 | 2,709.24 | 63.68 |
| BTRD | 236.2728 | 87,690.72 | 2,710.21 | 63.16 |
| CLT | 236.7652 | 87,688.38 | 2,374.00 | 37.56 |
| Bit-exact | 236.2851 | 87,696.06 | 2,707.14 | 63.57 |

Pooled samples total 1,382,400,000 for BTPE, 345,600,000 per other binomial method and 115,200,000 for Bit-Exact. Integer coefficients confirmed the mean and both tails from binomial probability ratios. V1.13 keeps the half step missing in V1.12.

Exact methods stayed within **1.5 standard errors** (flag above six). These checks assume independent samples and cannot validate stream independence or rarer tails. Approximate CLT at K = 24 produced **41.1% fewer** 4σ events and is excluded from the pass criterion.

## Other checks

- Five kernels matched 2,640 independent Python counts at 22 lengths, including partial words, 1,024-bit boundaries and 350,757.
- Three exact binomial methods passed bounds, mean, second moment and cache changes across 19 sizes including 59–61, with 100,000 draws each.
- All graph/file combinations preserved the seven-sample stopped batch and maximum. Rankings excluded stopped and failed runs.
- Checked controls, limits, thresholds, malformed files, unsigned legacy and wide half steps, size mismatches and name conflicts. Independent decoding verified moments, maxima and thresholds in two 300,006-sample files.
- Local app and unsigned setup built. Hidden UI tests exclude visible display, installer interaction and disk failures.

## Repeat the comparison

Regression tracks current source. The paired commands select historical sources. See [V1.14 worker results](WORKER_TESTS.md).

Use a local copy outside Dropbox, Python 3.10+, PureBasic 6.50 x64 on PATH and new CSV names. Builds use temporary folders.

```powershell
python -B tests/regression.py
python -B tests/benchmark.py --source Coinflip_V1.13.pb --baseline Coinflip_V1.12.pb --output build/binomial.csv
python -B tests/benchmark.py --source Coinflip_V1.13.pb --baseline Coinflip_V1.12.pb --methods Bit --repeats 1 --output build/paired-bit.csv
python -B tests/benchmark.py --source Coinflip_V1.13.pb --baseline Coinflip_V1.12.pb --methods BTPE --offset 3 --repeats 9 --output build/default-extra.csv
python -B tests/accuracy.py build/binomial.csv build/paired-bit.csv build/default-extra.csv
```
