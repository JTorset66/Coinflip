# Coinflip CPU and worker checks

## V1.17 on 24 December 2026

### BTPE graph processing

Windows 11 x64, Ryzen AI 9 HX 370, PureBasic 6.50 x64. Each entry is the median worker time in milliseconds across four seeds. Each seed ran with the graph on and off in both versions, with execution order varied. All runs used 576 workers, 10,000 samples per block, 350,757 flips per sample and file output off. The driver uses the real worker pool and a hidden main window. Times exclude setup and the final chart redraw.

| Samples | Blocks per worker | V1.16 off | V1.16 on | V1.17 off | V1.17 on | Reduction in graph-on time |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 115,200,000 | 20 | 502 | 595 | 499 | 507 | 15% |
| 576,000,000 | 100 | 2,544 | 2,972 | 2,518 | 2,563 | 14% |

The median time added by graph collection fell from 18.4% to 1.5% at standard settings and from 16.8% to 1.8% in the longer run. Percentages use the unrounded medians. Results vary with CPU, thermal conditions and other workloads.

Every maximum matched for the same workload and seed. All 65,536 histogram counters matched between versions. For each graph-on run the test reconstructed the mean and population variance independently from integer counts, including half-head deviations. The differences were below 0.000001 heads and 0.00001 heads squared, respectively.

When the graph is enabled and file output is off, batches of at least 2,048 samples with up to 370,000 flips per sample use integer half-head units and a worker-local histogram. Other workloads retain the general path. No samples are skipped. The seeded generators and BTPE acceptance rules are unchanged.

Reproduce with fresh output filenames.

```powershell
python -B tests/graph_btpe.py --output build/graphs.csv
python -B tests/graph_btpe.py --blocks 100 --repeats 4 --output build/graphs-long.csv
```

## V1.16 on 24 December 2026

Windows 11 x64, Ryzen AI 9 HX 370, PureBasic 6.50 x64. These measurements compare the V1.15 AVX-512 kernel with the revised kernel under the same hidden-window worker harness. Each pair used identical seeds, inputs and worker counts. The order alternated. Times are rounded medians for 24 workers, 350,757 flips per sample, output disabled.

| Samples | Graph | Pairs | V1.15, ms | V1.16 kernel, ms |
| ---: | --- | ---: | ---: | ---: |
| 4,800,000 | On | 4 | 616 | 558 |
| 48,000,000 | On | 3 | 6,149 | 5,667 |
| 48,000,000 | Off | 3 | 6,218 | 5,663 |

The AVX-512 path combines three-input XOR operations, processes four full rounds per loop and sums counts in registers. Every pair matched the maximum and, with graph collection on, all 65,536 histogram counts. The scalar reference checked 31,500 head counts including the extra unrolled-loop boundaries. The other kernels and the seeded stream order are unchanged.

The maximum estimate is outside the worker timer. A separate benchmark ran the two approximation procedures in one optimized executable, using seven batches of 500,000 calls for each sample count. At 4,800,000 samples the median fell from 54 to 26 nanoseconds. All three outputs matched exactly in 30,003 comparisons. Direct fair-coin probabilities with a precomputed table took 19,454 nanoseconds at that setting. The normal extreme-value approximation remains in use.

## V1.15 baseline

**24 December 2026**  |  Windows 11 x64  |  Ryzen AI 9 HX 370  |  PureBasic 6.50 x64

## Standard workload

Times are medians of three runs per setting. Each worker processed 20 blocks of 10,000 samples. Each sample used **350,757** fair flips. File output was off. The harness runs the actual worker pool and UI loop with the window hidden. Times cover worker release through completion and exclude worker creation, stream initialization and final UI rendering. The graph option includes the collection and merge of graph data.

| Path | Workers | Samples | Graph on, ms | Graph off, ms |
| --- | ---: | ---: | ---: | ---: |
| Bit-Exact SWAR | 24 | 4,800,000 | 3,792 | 3,832 |
| Bit-Exact POPCNT | 24 | 4,800,000 | 2,074 | 2,045 |
| Bit-Exact AVX | 24 | 4,800,000 | 2,353 | 2,346 |
| Bit-Exact AVX2 | 24 | 4,800,000 | 1,225 | 1,263 |
| Bit-Exact AVX-512 | 24 | 4,800,000 | 618 | 623 |
| Bit-Exact Auto, AVX-512 | 24 | 4,800,000 | 616 | 616 |
| Binomial BTPE | 576 | 115,200,000 | 566 | 491 |

The two samplers have different default workloads. Use equal worker counts or equal total samples for direct comparisons. Across these three trials, turning off the graph had little effect on Bit-Exact. The graph-off BTPE median was 13% lower than its graph-on median. These measurements describe one processor. The five kernels were explicitly selected on this machine. Older physical CPUs still need testing.

## Correctness

- All five fused kernels matched an independent scalar implementation for three seeds, two workers and 1,035 lengths. All 31,050 head counts and the initial and final states of the 16 streams matched. Lengths include 1 through 1,025 and the standard 350,757.
- With seed 81,239,456 the complete 65,536-bin histograms matched across every supported fused path, including Auto. All graph-on and graph-off runs reported the same maximum, displayed as 1,605 whole heads. Repeated seeds test reproducibility and do not add independent statistical evidence.
- The buffered compatibility path passed 2,640 checks using known input bits across the same five CPU paths.
- The binomial comparison matched 1,050,624 saved deviations per method with the earlier V1.13 reference, comparing counts independently of batch ordering.
- The UI checks covered all three sampler choices, automatic and manual workers, Reset, the 1,024-worker preset, stop handling, whole-head formatting, exact half-steps in saved data, thresholds and log analysis.

## Reproduce

Use a disposable checkout with the x64 PureBasic compiler on PATH and Python 3.10 or later. Choose new output filenames for each run.

```powershell
python -B tests/streams.py
python -B tests/regression.py
python -B tests/compare_output.py
python -B tests/cpu_paths.py --repeats 3 --output build/cpu-results.csv
```

Add `--buffered` to include the previous RandomData source. It uses its own random draws. The test CSV retains measurement precision. A blank mean means graph collection was off.
