"""Compile an isolated test program. Only temporary fixtures are written."""
from math import comb
from pathlib import Path
import random
import statistics
import struct
import tempfile

from accuracy import reference
from benchmark import CURRENT, build, execute, hidden, replace_once

LENGTHS = [1, 2, 31, 63, 64, 65, 511, 512, 959, 960, 961, 962, 1000, 1023,
           1024, 1025, 1984, 1985, 2047, 2048, 2049, 350757]
N = 24


def known_bits(folder):
    gen = random.Random(235711)
    expected = {}
    with (folder / "bits.bin").open("wb") as f:
        for n in LENGTHS:
            expected[n] = []
            bits = 64 * ((n + 63) // 64)
            mask = (1 << n) - 1
            for _ in range(N):
                x = gen.getrandbits(bits)
                f.write(x.to_bytes(bits // 8, "little"))
                expected[n].append(abs(2 * (x & mask).bit_count() - n))
    return expected


def check_standard_reference():
    # Exact central binomial counts for the odd default workload.
    n = 350757
    peak, total = comb(n, n // 2), 1 << n
    expected = reference(n)
    assert abs(expected[0] - ((n+1)//2)*peak/total) < 1e-9
    assert expected[1] == n / 4
    for z in (3, 4):
        x, count, central = n // 2, peak, 0
        while (n - 2*x)**2 < z*z*n:
            central += 2*count
            count = count*x // (n-x+1)
            x -= 1
        assert abs(expected[z-1] - (total-central)/total) < 1e-12
    print("Standard mean and tail probabilities verified with integer binomial counts.")


def main():
    check_standard_reference()
    src = hidden(CURRENT.read_text(encoding="utf-8-sig")).split("\nInitDpiScale()\n")[0]
    src = replace_once(src, "Procedure CoinFlipSimulation64_RunOnce(threadIndex.q)",
                       "Global fixture.i, interrupt.i\nProcedure CoinFlipSimulation64_RunOnce(threadIndex.q)")
    src = replace_once(src, "        RandomData(@randomQuadBuffer(), quadsNeeded * SizeOf(Quad))", """
        If fixture
          ReadData(fixture, @randomQuadBuffer(), quadsNeeded * 8)
        Else
          FillMemory(@randomQuadBuffer(), quadsNeeded * 8, 255)
        EndIf
        If interrupt And flipIndex = 7 : stopRequested = 1 : EndIf""")
    tests = Path(__file__).with_name("checks.pbi").read_text(encoding="utf-8")
    tests = tests.replace("@lengths@", ",".join(map(str, LENGTHS))).replace("@count@", str(N))
    with tempfile.TemporaryDirectory() as d:
        folder = Path(d)
        ref = known_bits(folder)
        (folder / "legacy.data").write_bytes(struct.pack("<5H", 0, 9, 32767, 32768, 65535))
        (folder / "bad.data").write_bytes(b"123")
        (folder / "bad.cfdata").write_bytes(b"0" * 24)
        (folder / "preserve.data").write_bytes(b"original")
        for name, value in (("parity", 2), ("range", 9), ("negative", -1)):
            (folder / (name + ".cfdata")).write_bytes(struct.pack("<8sQi", b"CFDATA1", 7, value))
        (folder / "short.cfdata").write_bytes(struct.pack("<8sQH", b"CFDATA1", 7, 3))
        result = execute(build(src + "\n" + tests, folder, "regression"))
        print(result)
        assert "PASS" in result
        assert (folder / "preserve.data").read_bytes() == b"original"
        paths = list(folder.glob("kernel_*.cfdata"))
        assert len(paths) >= len(ref) and len(paths) % len(ref) == 0
        for path in paths:
            n = int(path.stem.split("_")[-1])
            magic, size, *values = struct.unpack("<QQ" + "I" * N, path.read_bytes())
            assert magic == 0x0031415441444643 and size == n
            assert values == ref[n], (path.name, values, ref[n])
        print(f"{len(paths)*N} individual bit-exact samples verified across {len(paths)//len(ref)} kernels.")
        assert (folder / "stopped.data").read_bytes() == struct.pack("<7H", *([50]*7))
        assert (folder / "high.data").read_bytes() == struct.pack("<H", 65535)
        assert (folder / "wide.cfdata").stat().st_size == 20
        for line in result.splitlines():
            if line.startswith("RUN "):
                _, name, mean, moment, peak, count = line.split()
                data = (folder / name).read_bytes()
                _, n = struct.unpack_from("<QQ", data)
                values = [v / 2 for v, in struct.iter_unpack("<I", data[16:])]
                assert len(values) == 2 * 3 * 50001 and n == 350757
                assert abs(statistics.mean(values) - float(mean)) < 1e-7
                assert abs(statistics.pvariance(values) - float(moment)) < 1e-5
                assert max(values) == float(peak)
                assert sum(v >= 300 for v in values) == int(count)
        assert result.count("RUN ") == 2
        print("Saved samples, maximum, moments and changed threshold verified independently.")


if __name__ == "__main__":
    main()
