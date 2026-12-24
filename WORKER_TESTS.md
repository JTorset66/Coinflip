# Coinflip V1.14 - speed and accuracy tests

**24 December 2026** - Windows 11 x64 - AMD Ryzen AI 9 HX 370 - 24 logical processors - PureBasic 6.50 x64

## Choosing a thread count

Use the 1,024-worker preset for a starting point. With the graph off, it took 0.492 seconds for 115.2 million samples, compared with 1.590 seconds in V1.13. This is 3.23 times the previous throughput. Disabling the graph in V1.14 reduced the median run time by 31.0% at this setting. Preparation time rose with worker count. The best count depends on the machine and workload.

The worker comparison used 350,757 flips per sample, BTPE, a local batch size of 512, a threshold of 2,658 and file output disabled. On and off refer to the Live graph setting. V1.14 places each worker's random generator state, cached value and flag 128 bytes apart in their respective arrays. The 1,024-worker tests used the new preset in V1.14 and custom entry in V1.13. The other counts used custom entry in both versions. The CPU-squared default is unchanged.

## Equal work - 115.2 million samples per run

Each block held 9,375 samples. Workers completed 12, 6 or 3 blocks each at 1,024, 2,048 or 4,096 workers respectively. This holds the total workload constant. Each cell shows the median of four runs. The four settings were tested in a balanced order with a fresh seed for each round.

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

Preparation starts at the call to StartSimulation and ends at worker release. It includes pool creation, initialization and waiting for every worker to become ready. The pool can be reused when the worker count stays unchanged. Preparation is the median across all 16 equal-work runs at that worker count. The last four columns are medians of elapsed seconds from StartSimulation through finalization including preparation. They exclude application launch and shutdown.

| Workers | Preparation (s) | V1.13 on | V1.13 off | V1.14 on | V1.14 off |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1,024 | 0.154 | 1.102 | 1.783 | 0.890 | 0.665 |
| 2,048 | 0.487 | 1.515 | 2.039 | 1.232 | 1.000 |
| 4,096 | 1.734 | 2.742 | 3.017 | 2.495 | 2.242 |

## Standard inputs per worker - 10,000 samples x 20 blocks

Each cell below shows the median of three trials with independent seed inputs. The total sample count doubles when the worker count doubles. Compare throughput across rows. The longer run times include more work.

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

- All 84 runs reached the requested worker count, sample total and 100% completion. The test checked the actual pool size and number of finished workers. Graph-on runs collected every sample. Graph-off runs left the plot count unchanged.
- Within all 21 sets of four trials at matching worker counts, workload and seed, the maximum deviation and final random generator states, cached values and flags matched. The graph-on means agreed within 0.000001 heads. Different worker counts distribute samples across different random streams.
- The benchmark used instrumented hidden-window builds of V1.13.2612.34375 and V1.14.2612.34407. Worker times use the program's high-resolution timer from release of the workers to the last worker finishing. Results apply to this computer. Small differences with overlapping ranges may be ordinary variation.
- The results also matched the previous experimental runs for the same worker count, workload and seed. These tests compare output and state. They do not prove the independence of random streams.
- The regression suite checked 128-byte spacing, the four policy choices, custom input locking, small sample sizes, cache switching, stopped runs, loading and saving data, and 2,640 bit-count comparisons across five CPU paths.
- With file saving enabled, a separate test reused a 1,024-worker pool for eight simulations per version. Each file held 1,050,624 deviations. For each of the four binomial methods, all four saved frequency distributions matched exactly across versions and graph settings. Worker batch order can differ across runs.

## Accuracy with default settings

An additional 12 V1.14 runs used the default 576 workers on this computer, 10,000 samples per block, 20 blocks per worker, 350,757 flips per sample and the graph on. Each row combines three seeds and 345.6 million samples. D is the absolute difference between heads and 175,378.5. The tail columns count deviations at least three or four standard deviations from that midpoint.

| Method | Median seconds | Mean D | Mean D squared | At least 3 sigma per million | At least 4 sigma per million |
| --- | ---: | ---: | ---: | ---: | ---: |
| Fair coin | - | 236.2727 | 87,689.25 | 2,710.87 | 63.79 |
| BTPE | 0.745 | 236.2813 | 87,695.74 | 2,710.65 | 64.35 |
| CPython | 0.828 | 236.2615 | 87,682.35 | 2,709.24 | 63.68 |
| BTRD | 0.868 | 236.2728 | 87,690.72 | 2,710.21 | 63.16 |
| CLT | 2.636 | 236.7652 | 87,688.38 | 2,374.00 | 37.56 |

The three exact binomial methods passed the six-standard-error checks in the accuracy script. CLT is an approximation and continues to undercount extreme events. Prefer BTPE when studying those events.

## Reproduce the checks

Use a disposable copy with Python 3.10 or newer and PureBasic 6.50 x64 on PATH. Use fresh CSV filenames on each run. The scripts compile test executables in temporary folders. The worker comparison can also run one workload at a time with `--workload equal` or `--workload standard`.

```powershell
python -B tests/regression.py
python -B tests/compare_output.py
python -B tests/workers.py --output build/workers.csv
python -B tests/benchmark.py --output build/standard.csv
python -B tests/accuracy.py build/standard.csv
```
