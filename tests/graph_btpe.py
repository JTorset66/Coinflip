"""Compare BTPE graph collection and independently validate its moments."""
import argparse
import csv
from pathlib import Path
import statistics
import struct
import tempfile

from benchmark import CURRENT, ROOT, build, execute, replace_once
from cpu_paths import driver


def graph_driver(source):
    code = replace_once(driver(source), "selectedRunSeed = 81239456", """
selectedRunSeed = Val(ProgramParameter(3))
SetGadgetText(#G_Runs, ProgramParameter(4))""")
    return replace_once(code, "StrD(deviationStatsMean,10))",
                        'StrD(deviationStatsMean,10)+" "+StrD(deviationStatsM2 / totalSamplesWritten,10))')


def check_moments(data, n, peak, mean, variance):
    # The standard 350,757 flips give half-integer deviations. Reconstruct
    # the first two moments with integer arithmetic before dividing.
    bins = struct.unpack("<65536Q", data)
    assert sum(bins) == n and peak < 65535
    assert max(i for i, hits in enumerate(bins) if hits) + 0.5 == peak
    total = sum((2*i + 1) * hits for i, hits in enumerate(bins))
    squares = sum((2*i + 1)**2 * hits for i, hits in enumerate(bins))
    assert abs(mean - total / (2*n)) < 1e-6
    assert abs(variance - (n*squares - total**2) / (4*n*n)) < 1e-5


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--blocks", type=int, default=20)
    parser.add_argument("--repeats", type=int, default=4)
    args = parser.parse_args()
    if min(args.blocks, args.repeats) < 1:
        parser.error("blocks and repeats must be positive")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    timings = {}
    with tempfile.TemporaryDirectory() as tmp, args.output.open("x", newline="") as out:
        folder = Path(tmp)
        versions = [ROOT / "Coinflip_V1.16.pb", CURRENT]
        apps = [build(graph_driver(src), folder, src.stem) for src in versions]
        writer = csv.writer(out)
        writer.writerow("trial seed version graph workers samples flips ms max mean variance".split())
        for trial in range(args.repeats):
            seed = 81239456 + 1771 * trial
            peaks, histograms = set(), set()
            # Rotate which version starts each paired run. Reverse alternate
            # rounds to balance the order of graph-on and graph-off cases.
            cases = [(0, 1), (1, 1), (1, 0), (0, 0)]
            shift = (trial // 2) % len(cases)
            cases = cases[shift:] + cases[:shift]
            for index, graph in (cases[::-1] if trial % 2 else cases):
                values = execute(apps[index], 1, 5, graph, seed, args.blocks, timeout=600).split()
                workers, samples, flips = map(int, values[:3])
                ms, peak, mean, variance = map(float, values[4:])
                assert samples == workers * 10000 * args.blocks and flips == 350757
                peaks.add(peak)
                if graph:
                    data = (folder / "bins").read_bytes()
                    check_moments(data, samples, peak, mean, variance)
                    histograms.add(data)
                name = versions[index].stem
                timings.setdefault((name, graph), []).append(ms)
                writer.writerow([trial, seed, name, graph, workers, samples, flips,
                                 ms, peak, mean if graph else "", variance if graph else ""])
                out.flush()
            assert len(peaks) == len(histograms) == 1
            print(f"Trial {trial+1} passed at {samples:,} samples", flush=True)
    for (name, graph), runs in timings.items():
        print(name, "graph", graph, "median ms", round(statistics.median(runs), 3))


if __name__ == "__main__":
    main()
