
"""Compare the five fused CPU implementations with an independent scalar model."""
import struct
import tempfile
from pathlib import Path

from benchmark import CURRENT, build, execute, hidden

MASK = (1 << 64) - 1
SIZES = list(range(1, 1026)) + [1535, 1536, 1537, 2047, 2048, 2049, 350757, 350758, 350720, 350721]
# Exercise zero through three leftover full rounds around each four-round group.
SIZES += [512 * count + offset for count in range(5, 10) for offset in (-1, 0, 1)]
KERNELS = ['SWAR', 'POPCNT', 'AVX', 'AVX2', 'AVX512']


def init(seed):
    state = []
    for _ in range(4):
        seed = (seed + 0x9e3779b97f4a7c15) & MASK
        x = (seed ^ (seed >> 30)) * 0xbf58476d1ce4e5b9 & MASK
        x = (x ^ (x >> 27)) * 0x94d049bb133111eb & MASK
        state.append(x ^ (x >> 31))
    return state


def rotate(x, bits):
    return ((x << bits) & MASK) | (x >> (64 - bits))


def scalar(state):
    a, b, c, d = state
    result = (rotate((a + d) & MASK, 23) + a) & MASK
    state[:] = [a ^ b ^ d, a ^ b ^ c, a ^ c ^ ((b << 17) & MASK), rotate(d ^ b, 45)]
    return result


def jump(state):
    out = [0] * 4
    for word in (0x180ec6d33cfd0aba, 0xd5a61266f0c9392c, 0xa9582618e03fc9aa, 0x39abdc4529b1661c):
        for bit in range(64):
            if (word >> bit) & 1:
                out = [x ^ y for x, y in zip(out, state)]
            scalar(state)
    return out


def reference(seed):
    streams = [init(seed)]
    for _ in range(15):
        streams.append(jump(streams[-1].copy()))

    def pack():
        return b''.join(struct.pack('<8Q', *v) for k in [0, 8] for v in zip(*streams[k:k+8]))

    start = pack()
    counts = []
    for n in SIZES:
        for t in [0, 8]:
            count = 0
            for group in range((n + 511) // 512):
                for lane in range(8):
                    valid = max(0, min(64, n - group * 512 - lane * 64))
                    count += (scalar(streams[t + lane]) & ((1 << valid) - 1)).bit_count()
            counts.append(count)
    return start, counts, pack()


DRIVER = """
OpenConsole()
Define streamTest.i, nTest.i, sizeFile.i, resultFile.i, addrTest.i, stepTest.i, resultTest.i
configuredKernelPolicy = Val(ProgramParameter(0))
SetKernelModeFromForce()
If activeKernelSupportLevel <> configuredKernelPolicy
  PrintN("UNAVAILABLE")
  End
EndIf
SeedBitStreams(Val(ProgramParameter(1)), 2)
sizeFile = ReadFile(#PB_Any, "sizes")
resultFile = CreateFile(#PB_Any, "results")
For streamTest = 0 To 1
  WriteData(resultFile, @bitStreams(streamTest * #BIT_WORKER_QUADS), 256)
Next
While Not Eof(sizeFile)
  nTest = ReadLong(sizeFile)
  stepTest = (nTest + 511) / 512
  For streamTest = 0 To 1
    addrTest = @bitStreams(streamTest * #BIT_WORKER_QUADS)
    SetBitMasks(addrTest, nTest)
    Select activeKernelSupportLevel
      Case 0 : resultTest = BitHeads_SWAR(addrTest, stepTest)
      Case 1 : resultTest = BitHeads_POPCNT(addrTest, stepTest)
      Case 2 : resultTest = BitHeads_AVX(addrTest, stepTest)
      Case 3 : resultTest = BitHeads_AVX2(addrTest, stepTest)
      Case 4 : resultTest = BitHeads_AVX512(addrTest, stepTest)
    EndSelect
    WriteLong(resultFile, resultTest)
  Next
Wend
For streamTest = 0 To 1
  WriteData(resultFile, @bitStreams(streamTest * #BIT_WORKER_QUADS), 256)
Next
CloseFile(sizeFile)
CloseFile(resultFile)
PrintN("OK")
End
"""


def main():
    src = hidden(CURRENT.read_text(encoding='utf-8-sig')).split('\nInitDpiScale()\n')[0]
    with tempfile.TemporaryDirectory() as directory:
        folder = Path(directory)
        (folder / 'sizes').write_bytes(struct.pack('<%dI' % len(SIZES), *SIZES))
        app = build(src + DRIVER, folder, 'streams')
        for seed in (0, 987654321, (1 << 63) - 1):
            start, expected, end = reference(seed)
            tested = []
            for level, name in enumerate(KERNELS):
                status = execute(app, level, seed)
                if status == 'UNAVAILABLE':
                    continue
                assert status == 'OK'
                data = (folder / 'results').read_bytes()
                assert data[:512] == start, (name, 'initial states')
                counts = struct.unpack('<%dI' % len(expected), data[512:-512])
                for k, (actual, wanted) in enumerate(zip(counts, expected)):
                    assert actual == wanted, (name, SIZES[k // 2], actual, wanted)
                assert data[-512:] == end, (name, 'final states')
                tested.append(name)
            assert 'SWAR' in tested
            print(seed, len(expected) * len(tested), 'counts and 16 streams passed', *tested)


if __name__ == '__main__':
    main()
