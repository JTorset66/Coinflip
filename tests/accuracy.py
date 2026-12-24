"""Read benchmark CSVs and compare exact deviations with a fair-coin model."""
import csv
from collections import defaultdict
from functools import lru_cache
from math import sqrt
from pathlib import Path
from statistics import mean, median
import sys


@lru_cache(maxsize=None)
def reference(n):
    # Relative probabilities starting at the lower mode, mirrored at n/2.
    # Ratios avoid the loss of precision in subtracting large log-factorials.
    sigma = sqrt(n / 4)
    k, weight = n // 2, 1.0
    total = first = tail3 = tail4 = 0.0
    while weight > 1e-40:
        d = n / 2 - k
        mass = weight if d == 0 else 2 * weight
        total += mass
        first += mass * d
        if d >= 3 * sigma:
            tail3 += mass
        if d >= 4 * sigma:
            tail4 += mass
        weight *= k / (n - k + 1)
        k -= 1
    return first / total, n / 4, tail3 / total, tail4 / total


def analyse(paths):
    groups = defaultdict(list)
    for path in paths:
        with Path(path).open(newline="") as f:
            for r in csv.DictReader(f):
                key = (r["method"], r["version"], int(r["flips"]), int(r["threads"]),
                       int(r["instances"]), int(r["blocks"]))
                assert int(r["samples"]) == key[3]*key[4]*key[5]
                groups[key].append(r)
    failed = []
    for key, rows in sorted(groups.items()):
        method, version, n, threads, instances, blocks = key
        mu, m2, p3, p4 = reference(n)
        samples = sum(int(r["samples"]) for r in rows)
        ms = median(float(r["ms"]) for r in rows)
        speed = median(int(r["cf_per_ms"]) for r in rows) / 1e9
        label = f"{version} {method:7} {len(rows)} runs {ms:10.3f} ms  {speed:7.3f} billion cf/ms"
        if rows[0]["tail3"] == "-1":
            print(label)
            continue
        obs = [mean(float(r[field]) for r in rows) for field in ["mean", "second_moment"]]
        obs += [sum(int(r[field]) for r in rows) / samples for field in ["tail3", "tail4"]]
        expected = [mu, m2, p3, p4]
        variances = [m2 - mu**2, n*(n-1)/8, p3*(1-p3), p4*(1-p4)]
        z = [(actual-target)/sqrt(var/samples) if var else 0
             for actual, target, var in zip(obs, expected, variances)]
        print(label, "mean, E[D^2], P(>=3 sigma), P(>=4 sigma)")
        print("observed", *[round(v, 10) for v in obs])
        print("expected", *[round(v, 10) for v in expected])
        print("standard errors", *[round(v, 2) for v in z])
        if method != "CLT" and max(map(abs, z)) > 6:
            failed.append(key)
    if failed:
        raise SystemExit(f"Investigate deviations above six standard errors: {failed}")


if __name__ == "__main__":
    if not sys.argv[1:]:
        raise SystemExit("Usage: python accuracy.py benchmark.csv [other.csv ...]")
    analyse(sys.argv[1:])
