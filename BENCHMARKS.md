# Coinflip V1.13 speed and accuracy

**24 December 2026** · Windows 11 x64 · AMD Ryzen AI 9 HX 370 · PureBasic 6.50 x64

Use **BTPE** for the standard workload. It had the shortest median time on this computer, and all four statistical checks agreed with a fair-coin model. Keep bit-exact mode for experiments that require individual random bits. Use an exact method when estimating rare events.

## Workload

Each run used 350,757 flips per sample, 10,000 instances per block and 20 blocks per worker. With 24 logical processors, the default CPU-squared policy started 576 workers. This gave **115,200,000 samples** per run, equivalent to **40,407,206,400,000 coin flips**. The binomial methods sample a heads count directly. Only bit-exact mode generates every bit.

Live graph collection was on, threshold 2,658, local batch 512, file output off and CLT K = 24. Each comparison changed only the sampler or method. Both versions were compiled with the same compiler, optimizer, thread safety and DPI settings. The test harness hid the window, added console reporting and used a high-resolution counter around the worker interval in both versions. Each trial ran in a fresh process. Timing began just before releasing the workers and ended when the last worker reported completion. Startup, worker creation and final UI refresh are excluded.

## Elapsed time

The baseline is V1.12.2605.14177 from revision `fc7191a`. The local V1.13 build is **1.13.2612.34375**. Times below are median seconds, with the full observed range in parentheses. Lower is faster.

| Method | Runs per version | V1.12 seconds | V1.13 seconds | V1.13 faster in |
| --- | ---: | ---: | ---: | ---: |
| BTPE, default | 12 | 1.645 (1.089–1.977) | **1.071 (1.035–1.107)** | 11 of 12 |
| CPython-style | 3 | 1.229 (1.177–1.727) | 1.159 (1.158–1.216) | 3 of 3 |
| BTRD | 3 | 1.273 (1.150–1.758) | 1.237 (1.154–1.269) | 2 of 3 |
| CLT, approximate | 3 | 4.907 (4.730–5.291) | 3.533 (3.495–3.548) | 3 of 3 |
| Bit-exact, auto | 1 | 94.530 | 93.162 | 1 of 1 |

Default median elapsed time decreased **34.9%**. V1.13 processed about **107.6 million samples per second**. The initial three pairs varied substantially, so nine more default pairs used fresh seeds. Both versions received the same sequence of per-worker seed inputs within each binomial pair. The harness alternated version order. Bit-exact trials used the normal random-bit source, so their inputs differed. These are measurements on one computer. CPU scheduling, power and other activity can change results. The single bit-exact pair cannot establish a sustained speed improvement.

## V1.13 accuracy

Let H be the heads count and D = |H − 175,378.5|. The signed count has variance n/4 = 87,689.25. The second moment of D equals that variance. The tail columns count deviations at least three or four standard deviations from the expected heads count. The first qualifying half-head values are 888.5 and 1,184.5 respectively. These are separate from the graph's configured threshold.

| Method | Mean D, heads | Mean D² | ≥3 sigma per million | ≥4 sigma per million |
| --- | ---: | ---: | ---: | ---: |
| Fair-coin reference | **236.2727** | **87,689.25** | **2,710.87** | **63.79** |
| BTPE | 236.2776 | 87,694.06 | 2,711.45 | 63.81 |
| CPython-style | 236.2615 | 87,682.35 | 2,709.24 | 63.68 |
| BTRD | 236.2728 | 87,690.72 | 2,710.21 | 63.16 |
| CLT | 236.7652 | 87,688.38 | 2,374.00 | 37.56 |
| Bit-exact | 236.2851 | 87,696.06 | 2,707.14 | 63.57 |

The table pools **1,382,400,000** BTPE samples, 345,600,000 per other binomial method and 115,200,000 bit-exact samples. The reference sums successive probability ratios around the binomial mode. A separate calculation using integer binomial coefficients confirmed the default mean and both tail probabilities. V1.12 used an integer midpoint for odd sample sizes. The accuracy table evaluates the corrected half-step metric in V1.13.

All exact-method results were within **1.5 standard errors** of the reference under the independent-sample model. The automated test flags an exact-method discrepancy above six standard errors. Agreement in these statistics does not establish independence of every random stream or accuracy for more extreme tails. CLT produced **41.1% fewer** four-sigma events than expected. Its approximation is left available for comparison and excluded from the exact-method pass criterion.

## Other checks

- Five bit-count paths matched **2,640** independent Python bit counts across 22 lengths, including partial words, 1,024-bit boundaries and the default workload.
- BTPE, BTRD and the CPython-style sampler passed bounds, mean and second-moment checks with 100,000 draws at each of 19 sizes, including 59, 60 and 61. Switching between cached table sizes was tested separately.
- Stopping after seven samples preserved the partial batch and maximum with the graph and file output independently on or off. Stopped and failed runs were excluded from rankings.
- Tests checked locked run settings, numeric limits, threshold changes, malformed input files, legacy unsigned values, wide half-step values, output size mismatch and a filename conflict. Two 300,006-sample saves were independently decoded and checked against the reported mean, variance, maximum and threshold count.
- The application and unsigned setup package were compiled locally. Automated UI tests used a hidden window. Manual display checks, interactive installer testing and physical disk failure tests remain outside these results.

## Repeat the comparison

This is the historical V1.13 comparison. The regression command now tests the current source. The benchmark commands below explicitly select the two historical versions. See [the current results](WORKER_TESTS.md).

Use a disposable copy outside Dropbox with PureBasic 6.50 x64 on PATH and Python 3.10 or later. The scripts use temporary directories and refuse to overwrite CSV files. Choose fresh filenames for another comparison.

```powershell
python -B tests/regression.py
python -B tests/benchmark.py --source Coinflip_V1.13.pb --baseline Coinflip_V1.12.pb --output build/binomial.csv
python -B tests/benchmark.py --source Coinflip_V1.13.pb --baseline Coinflip_V1.12.pb --methods Bit --repeats 1 --output build/paired-bit.csv
python -B tests/benchmark.py --source Coinflip_V1.13.pb --baseline Coinflip_V1.12.pb --methods BTPE --offset 3 --repeats 9 --output build/default-extra.csv
python -B tests/accuracy.py build/binomial.csv build/paired-bit.csv build/default-extra.csv
```
