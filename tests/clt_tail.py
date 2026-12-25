"""Estimate CLT tail error at the default workload without waiting for a rare hit."""
from cmath import sinh
from math import comb, factorial, fsum, isclose, pi, sqrt

N = 350757
T = 2658


def binomial_tail(n, distance):
    # Exact integer coefficients, with both matching tails. n is odd here.
    first = (n + 1) // 2 + distance
    counts = term = comb(n, first)
    for h in range(first, n):
        term = term * (n - h) // (h + 1)
        counts += term
    return (counts * 2) / (1 << n)


def clt_tail(k, z, step=0.125):
    # Unit-variance sum of k centred uniforms. Integrate its two-sided tail
    # on a shifted contour so probabilities near 1e-19 avoid cancellation.
    from cmath import exp
    if z >= sqrt(3 * k):
        return 0.0
    def term(t):
        s = complex(z, t)
        a = s * sqrt(3 / k)
        return (exp(-s * z) * (sinh(a) / a)**k / s).real
    return 2 * step / pi * fsum([0.5 * term(0)] + [
        term(i * step) for i in range(1, int(48 / step) + 1)])


def main():
    # Cross-check against direct integration of the unit cube for small k.
    for k in (12, 24, 64):
        z = 4.0
        x = k / 2 - z * sqrt(k / 12)
        ref = 2 * fsum((-1)**j * comb(k, j) * (x-j)**k
                       for j in range(int(x) + 1)) / factorial(k)
        assert isclose(clt_tail(k, z), ref, rel_tol=1e-9)
    # Nearest-count rounding puts the boundary at exactly T for odd N.
    z = 2 * T / sqrt(N)
    fair = binomial_tail(N, T)
    print("Fair tail", fair)
    for k in (24, 27, 32, 64, 256, 1024, 4096, 8192, 16384, 27000, 28000, 29000, 30000, 32768, 210454):
        # With K=32 the corner ends between 1 and 2. Only two terms
        # contribute to the exact volume for continuous uniforms.
        x = k / 2 - z * sqrt(k / 12)
        if k in (27, 32):
            p = 2 * fsum((-1)**j * comb(k, j) * (x-j)**k
                         for j in range(int(x) + 1)) / factorial(k)
            if k == 32:
                assert 2.98e12 < fair / p < 3.01e12
                print("K=32 fair / CLT", fair / p)
        else:
            p = clt_tail(k, z)
        if k >= 64:
            assert isclose(p, clt_tail(k, z, 0.0625), rel_tol=1e-8)
        print(k, p, "relative error %", 100 * (p / fair - 1))
    assert clt_tail(24, z) == 0
    assert clt_tail(27000, z) < 0.99 * fair < clt_tail(28000, z) < fair


if __name__ == "__main__":
    main()
