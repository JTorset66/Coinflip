"""Measure the cost of K on the same machine using the real CLT sampler."""
from math import ceil, sqrt
from pathlib import Path
from tempfile import TemporaryDirectory

from benchmark import CURRENT, benchmark_source, build, execute, replace_once
from clt_tail import clt_tail


def main():
    source = replace_once(benchmark_source(CURRENT), "Define methodId.i = Val(ProgramParameter(0))", """
If GetGadgetText(#G_BinomK) <> "32" : End 4 : EndIf
SetGadgetText(#G_BinomK, ProgramParameter(3))
SetGadgetText(#G_Instances, "1000")
Define methodId.i = Val(ProgramParameter(0))""")
    with TemporaryDirectory() as tmp:
        app = build(source, Path(tmp), "clt-speed")
        for k, blocks in [(32, 100), (28000, 1), (28000, 1), (32, 100)]:
            result = execute(app, 2, 123456789, blocks, k)
            workers, flips, size, runs, samples, ms, mean, moment, peak, t3, t4 = result.split()
            assert int(samples) == int(workers) * blocks * 1000 and int(flips) == 350757
            # Observed distances are half-integers for the odd sample size.
            # Compare against the rounded sum of uniforms, not a Gaussian.
            sigma = sqrt(int(flips)) / 2
            for multiple, hits in ((3, int(t3)), (4, int(t4))):
                threshold = ceil(multiple * sigma - 0.5)
                p = clt_tail(k, threshold / sigma)
                expected = int(samples) * p
                assert abs(hits - expected) < 6 * sqrt(expected * (1-p)), (k, hits, expected)
                print(f"K={k} {multiple} sigma observed {hits}, CLT estimate {expected:.0f}")
            print(k, workers, samples, ms, round(1000 * int(samples) / float(ms)), mean,
                  round((float(moment) - float(mean)**2)**0.5, 3), t3, t4, flush=True)


if __name__ == "__main__":
    main()
