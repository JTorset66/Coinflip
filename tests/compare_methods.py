"""Alternate fixed-seed runs of two versions, comparing every histogram bin."""
import argparse
from pathlib import Path
from statistics import median
from tempfile import TemporaryDirectory

from benchmark import CURRENT, build, execute, replace_once
from graph_btpe import graph_driver, check_moments


# (sampler, method, blocks per worker). Buffered uses a smaller workload
# so a comparison finishes quickly. Both versions always do identical work.
CASES = {
    "BTPE-ASM": (1, 4, 20), "BTPE": (1, 0, 20), "BTRD": (1, 1, 20),
    "CPython": (1, 3, 20), "CLT": (1, 2, 20), "Bit": (0, 0, 20),
    "Buffered": (2, 1, 1),
}


def fixture(path):
    # Explicitly set K on both sides so changing defaults cannot look like
    # a faster implementation. Only the binomial family uses method IDs 0..4.
    code = replace_once(graph_driver(path),
                        "SetGadgetState(#G_BinomMethod, Val(ProgramParameter(5)))",
                        """SetGadgetState(#G_BinomMethod, Val(ProgramParameter(5)))
SetGadgetText(#G_BinomK, "32")
HandleConfigurationComboChange(#G_BinomMethod, #PB_EventType_Change)""")
    return replace_once(code, "If timerMS <= 0 : End 6 : EndIf", """
If timerMS <= 0 : End 6 : EndIf
If testMode = #MODE_BINOMIAL
  If configuredBinomialMethod <> Val(ProgramParameter(5)) : End 8 : EndIf
  If configuredBinomialMethod = 2 And configuredBinomialCltK <> 32 : End 9 : EndIf
EndIf""")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("baseline", type=Path)
    parser.add_argument("--source", type=Path, default=CURRENT)
    parser.add_argument("--methods", nargs="+", choices=CASES, default=list(CASES))
    parser.add_argument("--repeats", type=int, default=4)
    parser.add_argument("--graph", type=int, choices=(0, 1), default=1)
    args = parser.parse_args()
    if args.repeats < 1:
        parser.error("repeats must be positive")
    rates = {name: ([], []) for name in args.methods}
    with TemporaryDirectory() as tmp:
        folder = Path(tmp)
        apps = [build(fixture(path), folder, f"paired{idx}") for idx, path in
                enumerate((args.baseline, args.source))]
        for trial in range(args.repeats):
            for j, name in enumerate(args.methods):
                mode, method, blocks = CASES[name]
                histogram = None
                for i in ((1, 0) if (trial+j) % 2 else (0, 1)):
                    v = execute(apps[i], mode, 5, args.graph, 123456789+trial, blocks, method).split()
                    workers, samples, flips = map(int, v[:3])
                    ms, peak, mean, variance = map(float, v[4:])
                    assert samples == workers * blocks * 10000 and flips == 350757
                    data = (folder / "bins").read_bytes()
                    check_moments(data, samples, peak, mean, variance)
                    if histogram is not None:
                        assert histogram == data, (name, trial, "different histograms")
                    histogram = data
                    rates[name][i].append(round(samples * flips / ms))
                print(trial+1, name, workers, samples, *[r[-1] for r in rates[name]], flush=True)
    for name, (old, new) in rates.items():
        print(name, "median cf/ms", round(median(old)), round(median(new)),
              "change %", round(100*(median(new)/median(old)-1), 2))


if __name__ == "__main__":
    main()
