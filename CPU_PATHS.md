# Coinflip CPU and worker checks

## V1.24 on 25 December 2026

Windows 11 x64, Ryzen AI 9 HX 370, PureBasic 6.50. Graph on, output off. The hidden-window test posted 120 messages 25 ms apart, then Stop. Latency measures message handling, excluding display scanout. Each row is one run.

| Version and method | Workers | 95th percentile | Maximum | Stop handled | Stop to finish |
| --- | ---: | ---: | ---: | ---: | ---: |
| V1.23 BTPE | 576 | 642 ms | 736 ms | 29 ms | 66 ms |
| V1.24 BTPE | 576 | <1 ms | 1 ms | 1 ms | 32 ms |
| V1.24 xoshiro256++ | 24 | 1 ms | 1 ms | <1 ms | 27 ms |
| V1.24 CLT, K = 28,000 | 576 | 1 ms | 1 ms | 1 ms | 26 ms |

BTPE measured 234.4 and 233.8 million samples/s respectively. A second comparison after the report window update measured 483 ms versus 1 ms at the 95th percentile, 24 ms versus 1 ms for Stop and 229.8 versus 221.0 million BTPE samples/s. The longest revised delay in that comparison was 24 ms. Timing varies with load. Run `python -B tests/responsiveness.py --compare` to repeat. The standard seeded BTPE, BTRD, CPython and xoshiro256++ results stayed within 1.25 standard errors for the four distribution checks.

With 350,757 flips and threshold 2,658, the two-sided fair probability is about 2.804 × 10⁻¹⁹. K = 24 cannot reach it. At K = 28,000, numerical integration of the rounded uniform-sum model gives 2.777 × 10⁻¹⁹, about 0.97% lower. This estimate assumes continuous independent draws. It is specific to that threshold.

Two 576-worker CLT trials per setting measured 81.2–81.3 million samples/s at K = 24 (57.6 million samples per run) and 93,094–95,419 at K = 28,000 (576,000 per run). Use BTPE exact for rare events. See [tail calculation](tests/clt_tail.py) and [timing](tests/clt_speed.py).

## V1.19 on 25 December 2026

### Automatic workers

Windows 11 x64 · Ryzen AI 9 HX 370 · 24 logical processors · PureBasic 6.50 x64. Automatic workers use L for xoshiro256++, 10L for Buffered RandomData and L² for Binomial. Limit 4,096. Manual overrides persist.

RandomData, AVX-512 VPOPCNTQ, output off. 48 million samples of 350,757 flips each. Blocks of 10,000 samples used 200 blocks per worker at 24 workers or 20 at 240.

| Build and run | Workers | Graph | Time (ms) | cf/ms |
| --- | ---: | --- | ---: | ---: |
| V1.18 original desktop log | 24 | On | 74,730 | 225,296,302 |
| V1.18 worker test | 240 | On | 40,270 | 418,085,954 |
| V1.19 desktop preview | 240 | On | 39,976 | 421,165,652 |
| V1.19 worker test | 240 | On | 40,552 | 415,180,752 |
| V1.19 worker test | 240 | Off | 41,262 | 408,039,208 |

V1.19 graph-on throughput rose **84%** over the 24-worker log. V1.18 reached similar rates with 240 workers selected manually. The default changed. Fresh random bits and single trials limit graph and CPU comparisons.

### Checks

- `tests/cpu_paths.py --buffered` checked workers, histogram totals and maxima. All five seeded paths matched. Buffered mean distance was 236 heads.
- `tests/regression.py` checked five zoom levels, worker policies, Reset, files, thresholds and saved values.
- `tests/rates.py` checked 87 headers and ten log entries. Four paired BTPE tests matched V1.16 with graph on and off.
- Seeded exact methods stayed within 1.25 standard errors. CLT (K = 24) gave 4,406 events at 4σ or more against about 7,348 expected in 115.2 million samples.

## V1.17 on 24 December 2026

### BTPE graph processing

Same PC and compiler. Four-seed median worker milliseconds, graph on and off, varied order. 576 workers, 10,000 samples/block, 350,757 flips/sample, output off. Hidden runs exclude setup and final redraw.

| Samples | Blocks per worker | V1.16 off | V1.16 on | V1.17 off | V1.17 on | Reduction in graph-on time |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 115,200,000 | 20 | 502 | 595 | 499 | 507 | 15% |
| 576,000,000 | 100 | 2,544 | 2,972 | 2,518 | 2,563 | 14% |

Graph overhead fell from 18.4% to 1.5% for standard runs and 16.8% to 1.8% for longer runs (unrounded medians). Load and temperature affect results.

Each matching seed and workload gave identical maxima and all 65,536 bins. Independent reconstruction agreed within 0.000001 heads for the mean and 0.00001 heads² for variance.

With graph on and output off, batches ≥2,048 and samples ≤370,000 flips use half-step integers and local histograms. The general path handles other cases. Both count every sample with unchanged generators and BTPE acceptance.

Reproduce with fresh output filenames.

```powershell
python -B tests/graph_btpe.py --output build/graphs.csv
python -B tests/graph_btpe.py --blocks 100 --repeats 4 --output build/graphs-long.csv
```

## V1.16 on 24 December 2026

Same PC and compiler. AVX-512 paired against V1.15 with identical seeds, 24 workers, 350,757 flips/sample and output off. Alternating hidden runs, rounded medians.

| Samples | Graph | Pairs | V1.15, ms | V1.16 kernel, ms |
| ---: | --- | ---: | ---: | ---: |
| 4,800,000 | On | 4 | 616 | 558 |
| 48,000,000 | On | 3 | 6,149 | 5,667 |
| 48,000,000 | Off | 3 | 6,218 | 5,663 |

Three-input XOR, four rounds per loop and register sums preserved maxima and all 65,536 graph bins. Scalar checks covered 31,500 counts including loop boundaries. Other kernels and stream order were unchanged.

Outside the worker timer, seven batches of 500,000 calls per size compared opening estimates in one optimized build. At 4.8 million samples the median fell from 54 to 26 ns. All three outputs matched in 30,003 comparisons. Precomputed direct probabilities took 19,454 ns. The opening estimate kept the normal approximation.

## V1.15 baseline

**24 December 2026**  |  Windows 11 x64  |  Ryzen AI 9 HX 370  |  PureBasic 6.50 x64

## Standard workload

Three-run medians, 20 blocks × 10,000 samples per worker, 350,757 flips/sample, no file. Hidden worker timing includes graph collection and merging, excludes pool creation, seeding and final rendering.

| Path | Workers | Samples | Graph on, ms | Graph off, ms |
| --- | ---: | ---: | ---: | ---: |
| Bit-Exact SWAR | 24 | 4,800,000 | 3,792 | 3,832 |
| Bit-Exact POPCNT | 24 | 4,800,000 | 2,074 | 2,045 |
| Bit-Exact AVX | 24 | 4,800,000 | 2,353 | 2,346 |
| Bit-Exact AVX2 | 24 | 4,800,000 | 1,225 | 1,263 |
| Bit-Exact AVX-512 | 24 | 4,800,000 | 618 | 623 |
| Bit-Exact Auto, AVX-512 | 24 | 4,800,000 | 616 | 616 |
| Binomial BTPE | 576 | 115,200,000 | 566 | 491 |

Compare equal workloads. Graph off made little difference for Bit-Exact and cut BTPE time 13%. All five kernels ran on this CPU. Older hardware remains untested.

## Correctness

- Five fused paths matched 31,050 scalar counts at 1,035 lengths, three seeds and two workers. All 16 streams matched at start and finish. Sizes included 1–1,025 and 350,757.
- Seed 81,239,456 matched every bin across paths including Auto. Maximum 1,605 displayed heads with either graph setting. Repeated seeds test replay only.
- Buffered mode matched 2,640 known counts on five paths.
- All binomial methods matched 1,050,624 saved V1.13 distances each, ignoring batch order.
- UI checks covered worker policies, historical sampler choices, Reset, 1,024 preset, Stop, whole and half steps, thresholds and Analyse.

## Reproduce

Use a local copy, Python 3.10+, PureBasic x64 on PATH and new CSV names.

```powershell
python -B tests/streams.py
python -B tests/regression.py
python -B tests/compare_output.py
python -B tests/cpu_paths.py --repeats 3 --output build/cpu-results.csv
```

Add `--buffered` for fresh RandomData. CSV values retain precision. A blank mean indicates graph off.
