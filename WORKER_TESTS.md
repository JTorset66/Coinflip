# Coinflip V1.14 - speed and accuracy tests

**24 December 2026** - Windows 11 x64 - AMD Ryzen AI 9 HX 370 - 24 logical processors - PureBasic 6.50 x64

## Worker choice in V1.14

At 1,024 workers and 115.2 million samples, graph-off time fell from 1.590 s to 0.492 s, **3.23× throughput**. Disabling the graph saved 31.0% in V1.14. More workers took longer to prepare. The best setting depends on hardware and workload.

BTPE, 350,757 flips/sample, batch 512, threshold 2,658, output off. On/off refers to Live graph. V1.14 spaced generator states, caches and flags 128 bytes apart. Only V1.14 used the 1,024 preset. Other tests used Custom. Automatic remained L².

## Equal work - 115.2 million samples per run

9,375 samples/block × 12, 6 or 3 blocks/worker at 1,024, 2,048 or 4,096 workers. Four balanced rounds with fresh seeds. Tables show medians and ranges.

### Worker execution time in seconds

| Workers | V1.13 on | V1.13 off | V1.14 on | V1.14 off |
| ---: | ---: | ---: | ---: | ---: |
| 1,024 | 0.928 | 1.590 | 0.713 | 0.492 |
| 2,048 | 1.009 | 1.532 | 0.719 | 0.491 |
| 4,096 | 0.975 | 1.255 | 0.731 | 0.490 |

### Millions of samples per second

| Workers | V1.13 on | V1.13 off | V1.14 on | V1.14 off |
| ---: | ---: | ---: | ---: | ---: |
| 1,024 | 124.2 | 72.5 | 161.5 | 234.1 |
| 2,048 | 114.2 | 75.2 | 160.3 | 234.4 |
| 4,096 | 118.1 | 91.8 | 157.6 | 234.9 |

### Range of execution times in seconds

| Workers | V1.13 on | V1.13 off | V1.14 on | V1.14 off |
| ---: | ---: | ---: | ---: | ---: |
| 1,024 | 0.909 to 0.944 | 1.377 to 1.717 | 0.702 to 0.720 | 0.489 to 0.495 |
| 2,048 | 0.980 to 1.144 | 1.387 to 1.611 | 0.715 to 0.724 | 0.488 to 0.498 |
| 4,096 | 0.948 to 0.989 | 1.179 to 1.330 | 0.729 to 0.739 | 0.490 to 0.497 |

### First run in a fresh process

Preparation includes pool creation, initialization and readiness (median of 16 runs per count). The last four columns cover StartSimulation through finalization in seconds, excluding launch and shutdown. Later runs can reuse the pool.

| Workers | Preparation (s) | V1.13 on | V1.13 off | V1.14 on | V1.14 off |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1,024 | 0.154 | 1.102 | 1.783 | 0.890 | 0.665 |
| 2,048 | 0.487 | 1.515 | 2.039 | 1.232 | 1.000 |
| 4,096 | 1.734 | 2.742 | 3.017 | 2.495 | 2.242 |

## Standard inputs per worker - 10,000 samples x 20 blocks

Three independent seeds per setting. Doubling workers doubles the samples. Compare throughput across rows.

### Worker execution time in seconds

| Workers | Samples | V1.13 on | V1.13 off | V1.14 on | V1.14 off |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1,024 | 204,800,000 | 1.585 | 2.540 | 1.260 | 0.879 |
| 2,048 | 409,600,000 | 3.008 | 4.606 | 2.545 | 1.746 |
| 4,096 | 819,200,000 | 5.722 | 7.201 | 5.140 | 3.537 |

### Millions of samples per second

| Workers | V1.13 on | V1.13 off | V1.14 on | V1.14 off |
| ---: | ---: | ---: | ---: | ---: |
| 1,024 | 129.2 | 80.6 | 162.6 | 232.9 |
| 2,048 | 136.2 | 88.9 | 160.9 | 234.6 |
| 4,096 | 143.2 | 113.8 | 159.4 | 231.6 |

### Range of standard workload times in seconds

| Workers | V1.13 on | V1.13 off | V1.14 on | V1.14 off |
| ---: | ---: | ---: | ---: | ---: |
| 1,024 | 1.581 to 1.674 | 2.092 to 2.841 | 1.254 to 1.267 | 0.873 to 0.880 |
| 2,048 | 3.004 to 3.038 | 3.128 to 5.029 | 2.536 to 2.551 | 1.741 to 1.747 |
| 4,096 | 5.700 to 5.784 | 6.173 to 8.163 | 5.123 to 5.173 | 3.494 to 3.547 |

## Checks and scope

- All 84 runs reached the requested pool size, finished worker count, sample total and 100%. Graph on collected every sample. Graph off preserved the prior plot.
- In 21 matched sets of four, maxima, generator states, cached values and flags matched. Graph means agreed within 0.000001 heads. Changing worker count redistributes streams.
- Hidden V1.13.2612.34375 and V1.14.2612.34407 builds timed worker release to last finish. Overlapping ranges may reflect ordinary variation on this PC.
- Earlier matching trials agreed. This cannot establish stream independence.
- Regression covered 128-byte spacing, four policies, input locking, small samples, cache changes, stopping, file I/O and 2,640 counts on five CPU paths.
- Eight saved runs per version reused 1,024 workers. All four distributions per binomial method matched across versions and graph choices (1,050,624 distances per file, ignoring order).

## Accuracy with default settings

12 graph-on runs at 576 workers × 20 blocks × 10,000 samples, 350,757 flips each. Each row combines three seeds and 345.6 million samples. D = |heads − 175,378.5|. Tails include 3σ and 4σ.

| Method | Median seconds | Mean D | Mean D squared | At least 3 sigma per million | At least 4 sigma per million |
| --- | ---: | ---: | ---: | ---: | ---: |
| Fair coin | - | 236.2727 | 87,689.25 | 2,710.87 | 63.79 |
| BTPE | 0.745 | 236.2813 | 87,695.74 | 2,710.65 | 64.35 |
| CPython | 0.828 | 236.2615 | 87,682.35 | 2,709.24 | 63.68 |
| BTRD | 0.868 | 236.2728 | 87,690.72 | 2,710.21 | 63.16 |
| CLT | 2.636 | 236.7652 | 87,688.38 | 2,374.00 | 37.56 |

All exact methods passed the six-standard-error check. CLT at K = 24 undercounted rare events. Prefer BTPE for those.

## Reproduce the checks

Use Python 3.10+, PureBasic 6.50 x64 on PATH and new CSV names in a local copy. Workers accepts `--workload equal` or `--workload standard`. Regression and saved output checks include current code.

```powershell
python -B tests/regression.py
python -B tests/compare_output.py
python -B tests/workers.py --output build/workers.csv
python -B tests/benchmark.py --source Coinflip_V1.14.pb --output build/standard.csv
python -B tests/accuracy.py build/standard.csv
```
