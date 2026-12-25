"""Exercise the file limits, packed stream and disk-full path without filling a drive."""
import struct
from pathlib import Path
from tempfile import TemporaryDirectory

from benchmark import build, execute, replace_once
from planner import driver


def source():
    s = driver().split('If ProgramParameter(0) = "measure"')[0]
    s = replace_once(s, 'Procedure.s InspectSaveVolume(path.s, *disk.SaveVolume)', r'''
Global fakeFat.i
Procedure.s InspectSaveVolume(path.s, *disk.SaveVolume)
  If fakeFat = 1
    *disk\fs = "FAT32"
    *disk\budget = $FFFFFFFF
    *disk\ceiling = $FFFFFFFF
    *disk\available = 100000000000
    ProcedureReturn ""
  EndIf''')
    s = replace_once(s, '    SetStorageBudget(*disk, capacity)', r'''    SetStorageBudget(*disk, capacity)
    If fakeFat = 2 : *disk\budget = 45054 : EndIf''')
    s = replace_once(s, '    totalSamplesPlanned = runForecast', '''    If fakeFat = 2 : runForecast = 1024 : EndIf
    totalSamplesPlanned = runForecast''')
    return s + r'''
Verify(Bool(GetGadgetState(#G_SaveToFile)=0 And CountGadgetItems(#G_OutputFormat)=4),"save off and formats")
Verify(Bool(GetGadgetState(#G_OutputFormat)=#OutputCompact And GetExtensionPart(SelectedOutputPath())="cfcomp"),"compact default")
SetGadgetText(#G_OutputPath,GetCurrentDirectory()+"my.run.cfcomp")
SetGadgetState(#G_OutputFormat,#OutputExact)
ApplyOutputFormat()
UpdateDerivedInfo()
Verify(Bool(GetGadgetState(#G_SaveToFile)=0 And SelectedOutputPath()=GetCurrentDirectory()+"my.run.cfdata"),"format leaves saving off")
SetGadgetText(#G_OutputPath,"my.run.CFCOMP")
UpdateDerivedInfo()
Verify(Bool(GetGadgetState(#G_OutputFormat)=#OutputCompact),"typed extension")
SetGadgetText(#G_OutputPath,"my.run.cfpack")
UpdateDerivedInfo()
Verify(Bool(OutputWidthBytes(SelectedOutputPath())=0 And GetGadgetState(#G_OutputFormat)=#OutputCompact),"old compact name")
SetGadgetState(#G_OutputFormat,#OutputWords)
ApplyOutputFormat()
UpdateDerivedInfo()
Verify(Bool(SelectedOutputPath()="my.run.cf16" And FindString(uiOutputCanvas\text,"16-bit, lossless")),"16-bit dropdown")
SetGadgetState(#G_OutputFormat,#OutputLegacy)
ApplyOutputFormat()
Verify(Bool(SelectedOutputPath()="my.run.data"),"legacy dropdown")
SetGadgetText(#G_OutputPath,"no-suffix")
Verify(Bool(SelectedOutputPath()="no-suffix.data"),"missing extension")
Verify(Bool(OutputDialogPath("a.cfcomp","b.cfcomp",#OutputExact)="a.cfdata"),"filter changed")
Verify(Bool(OutputDialogPath("a.data","b.cfdata",#OutputExact)="a.data"),"typed dialog suffix")
Verify(Bool(OutputDialogPath("a","b.data",#OutputCompact)="a.cfcomp"),"no dialog suffix")
ResetToDefaults()
Verify(Bool(GetGadgetState(#G_OutputFormat)=#OutputCompact And GetExtensionPart(SelectedOutputPath())="cfcomp"),"reset to compact")
PrintN("Format dropdown, typed paths, Browse, legacy compact and Reset passed")
Define v.SaveVolume, num.q, k.i, i.i, n.q, value.q, bits.i, cap.q, f.i, issue.s
Define Dim testBatch.l(96)
Verify(Bool(SingleFileLimit("UNKNOWN", 4096) = 0), "unknown")
Verify(Bool(SingleFileLimit("FAT32", 4096) = 4294967295), "FAT32")
Verify(Bool(SingleFileLimit("ReFS", 4096) = 17592186040320), "ReFS")
Verify(Bool(SingleFileLimit("NTFS", 4096) = 17592185978880), "NTFS")
Verify(Bool(SingleFileLimit("EXT4", 4096) = 17592186040320), "ext4")
For i=1 To 5
  Verify(Bool(SingleFileLimit(StringField("Btrfs|APFS|XFS|HFS+|exFAT",i,"|"),4096)=#MAX_COUNT), "64-bit filesystem")
Next
Verify(Bool(SavedBytes(115200000, 18, 24) = 259200024), "packed standard")
Verify(Bool(SavedBytes(115200000, 32, 16) = 460800016), "normal standard")
Verify(Bool(SavedBytes(#MAX_COUNT - 1, 32, 16) = -1), "overflow")
For bits=1 To 32
  For i=1 To 5
    num = Val(StringField("4095|4294967295|17592185978880|1125899906842624|9223372036854775807",i,"|"))
    cap = SampleCapacity(num,bits,24)
    Verify(Bool(cap > 0 And SavedBytes(cap,bits,24) > 0 And SavedBytes(cap,bits,24) <= num),"fits " + Str(bits))
    If cap < #MAX_COUNT - 1
      value = SavedBytes(cap+1,bits,24)
      Verify(Bool(value < 0 Or value > num),"next rejected " + Str(bits))
    EndIf
  Next
Next
v\available = 500000
v\cluster = 4096
v\ceiling = $FFFFFFFF
SetStorageBudget(@v,1073741824)
Verify(Bool(v\budget = 0), "no reserve")
Verify(Bool(InspectSaveVolume("missing\missing.cfdata",@v) <> ""), "missing folder")
Verify(Bool(InspectSaveVolume("\\example.invalid\test\out.cfdata",@v) <> ""), "unknown share")
For i=0 To CountProgramParameters()-1
  issue = InspectSaveVolume(ProgramParameter(i), @v)
  PrintN("DRIVE " + v\root + " " + v\fs + " unit=" + Str(v\cluster) + " free=" + Str(v\available) + " reserved=" + Str(v\reserve) + " budget=" + Str(v\budget) + " standard=" + Str(SampleCapacity(v\budget,32,16)) + " compact=" + Str(SampleCapacity(v\budget,18,24)) + " " + issue)
Next
SetGadgetState(#G_SaveToFile,1)
SetGadgetText(#G_OutputPath,"fit.cfdata")
SetGadgetText(#G_Flips,"350757")
SetGadgetText(#G_BufferMiB,"1")
fakeFat = 1
autoGoal = #False
SetGadgetText(#G_FlipGoal,FlipText(1073741819,350757))
Verify(Bool(ValidateSettings() = ""), "last FAT32 exact sample")
SetGadgetText(#G_FlipGoal,FlipText(1073741820,350757))
issue = ValidateSettings()
Verify(Bool(FindString(issue, "exceeds") > 0),"reject FAT32 overrun " + issue)
UpdateDerivedInfo()
Verify(Bool(FindString(uiOutputCanvas\text, "Too large") > 0),"warning")
SetGadgetState(#G_OutputFormat,#OutputCompact)
ApplyOutputFormat()
UpdateDerivedInfo()
Verify(Bool(SelectedOutputPath()="fit.cfcomp" And FindString(uiOutputCanvas\text,"Too large")=0),"update limit")
Verify(Bool(ValidateSettings() = ""), "same plan fits compact")
fakeFat = 0
PrintN("File limits and overflow passed")
Verify(Bool(PreferredWidth(#Adaptive, 3, 100000) = 0),"few flips use fixed bits")
Verify(Bool(PreferredWidth(#Adaptive, 350757, 1) = 0),"avoid block overhead")
Verify(Bool(PreferredWidth(#Adaptive, 350757, 115200000) = #Adaptive),"standard adaptive")
For k=1 To 30
  n = (1 << (k+1)) - 1
  For i=1 To 9
    num = Val(StringField("24|25|27|1024|2328|2329|4294967295|17592185978880|9223372036854775807",i,"|"))
    Define formatId.i
    For formatId=#DirectWords To 0
      cap = OutputCapacity(num,formatId,n)
      Verify(Bool(MaxFileBytes(cap,formatId,n) >= 24 And MaxFileBytes(cap,formatId,n) <= num),"budget")
      If cap < #MAX_COUNT-1
        value = MaxFileBytes(cap+1,formatId,n)
        Verify(Bool(value < 0 Or value > num),"worst case overrun")
      EndIf
    Next
  Next
Next
PrintN("Adaptive selection and worst-case sizes passed")
; Stretch and shrink the observed range separately from the sample size.
; Check raw fallback, Rice coding, terminal padding and high-bit outliers.
Define Dim decodedBlock.l(1023)
Define Dim stageBlock.l(1023)
Define Dim encodedBlock.a(4096)
Define trial.i, usedBytes.i, records.i, span.i, sawRice.i, sawRaw.i
For k=1 To 30
  For trial=0 To 11
    records = Val(StringField("1|2|7|8|9|31|32|33|127|255|1023|1024", trial+1, "|"))
    span = (1 << k)-1
    For i=0 To records-1
      value = ((i*15485863 + k*31) & span)
      If trial%2 : value >> 4 : EndIf
      stageBlock(i) = value*2 + (trial&1)
    Next
    If trial%3 = 0 : stageBlock(records-1) = span*2 + 1 : EndIf
    usedBytes = EncodeRiceBlock(@stageBlock(),records,k,@encodedBlock())
    Verify(Bool(usedBytes<=1+(records*k+7)/8),"block upper bound")
    If encodedBlock(0)<128 : sawRice+1 : Else : sawRaw+1 : EndIf
    Verify(Bool(DecodeRiceBlock(@encodedBlock(),usedBytes,records,k,@decodedBlock())=usedBytes),"decode block")
    For i=0 To records-1
      Verify(Bool(decodedBlock(i)=(stageBlock(i)>>1)),"block round trip")
    Next
  Next
Next
Verify(Bool(sawRice And sawRaw),"both encodings")
PrintN("360 varying blocks passed across 1 to 30 bits")
For k=1 To 32
  If k < 31 : n = (1 << (k+1)) - 1 : EndIf
  If k = 31 : n = 1 : EndIf
  If k = 32 : n = 350758 : EndIf
  configuredFlipsPerSample = n
  outputFilePath = "width" + Str(k) + ".cfpack"
  For i=0 To 96
    testBatch(i) = ((i * 15485863) % ((n >> 1) + 1)) * 2 + (n & 1)
  Next
  testBatch(96) = n
  Verify(OpenRunOutput(outputFilePath,0), "open " + outputIssue)
  StoreBatch(@testBatch(0),13)
  StoreBatch(@testBatch(13),84)
  Verify(CommitRunOutput(97),"commit width " + Str(k) + " " + outputIssue)
  issue = ReadDeviationFile(outputFilePath)
  Verify(Bool(issue = "" And deviationStatsCount = 97 And deviationStatsMaxValue = n * 0.5), "load " + Str(k) + " " + issue)
Next
For k=1 To 4
  Verify(Bool(ReadDeviationFile("invalid"+Str(k)+".cfpack") <> "" And deviationStatsCount = 97),"invalid packed file")
Next
PrintN("Widths, padding, lengths and invalid values passed")
Define Dim extremes.l(2048)
For k=1 To 5
  n = Val(StringField("350757|350758|2147483647|2147483646|3",k,"|"))
  configuredFlipsPerSample = n
  For i=0 To 2048
    value = 0
    If i>=1024 : value = (i-1024)%4 : EndIf
    If i=1024 : value=65534 : EndIf
    If i=1025 : value=65535 : EndIf
    If i=1026 : value=65536 : EndIf
    If i=2048 : value=n>>1 : EndIf
    extremes(i) = 2*MinIntValue(value,n>>1) + (n&1)
  Next
  For formatId=1 To 2
    outputFilePath="extreme"+Str(k)+StringField(".cfcomp|.cf16",formatId,"|")
    Verify(OpenRunOutput(outputFilePath,0,2049),"open extremes")
    StoreBatch(@extremes(),3)
    StoreBatch(@extremes(3),1018)
    StoreBatch(@extremes(1021),1028)
    Verify(CommitRunOutput(2049),"commit extremes")
    issue = ReadDeviationFile(outputFilePath)
    Verify(Bool(issue="" And deviationStatsCount=2049 And deviationStatsMaxValue=n*0.5),"extremes "+Str(k)+" "+issue)
  Next
Next
For k=1 To 9
  Verify(Bool(ReadDeviationFile("bad"+Str(k)+StringField(".cfcomp|.cf16",1+Bool(k>6),"|")) <> "" And deviationStatsCount = 2049),"reject corrupt "+Str(k))
Next
PrintN("Half steps, all heads, direct extensions, old packing and corrupt data passed")
outputFilePath="preserve.cfdata"
configuredFlipsPerSample=350757
For k=1 To 3
  stopRequested = 0
  Verify(OpenRunOutput(outputFilePath,1),"pressure open")
  StoreBatch(@testBatch(), 8)
  Select k
    Case 1 : saveDisk\reserve = #MAX_COUNT - 1000000
    Case 2 : saveDisk\serial ! 1
    Case 3 : saveDisk\budget = outputWritten + 31
  EndSelect
  FlushBuffer()
  Verify(Bool(outputFailed And stopRequested And outputWritten = 16), "write guard " + Str(k))
  Verify(Bool(Not CommitRunOutput(8) And FileSize(outputTempPath) = -1), "clean temporary")
Next
stopRequested=0
PrintN("Disk pressure, changed volume and hard byte stop passed")
SetGadgetState(#G_ThreadPolicy,2)
SetGadgetText(#G_CustomThreads,"1")
SetGadgetState(#G_SamplerMode,1)
HandleConfigurationComboChange(#G_SamplerMode,#PB_EventType_Change)
SetGadgetState(#G_LiveGraph,1)
SetGadgetText(#G_FlipGoal,FlipText(2000013,350757))
autoGoal = #False
For k=0 To 2
  SetGadgetState(#G_LiveGraph,Bool(k<>1)) ; Test the final-only histogram with .cfcomp.
  ApplyPlotUIRules()
  outputFilePath = GetCurrentDirectory() + "paired." + StringField("cfdata|cfcomp|cf16",k+1,"|")
  SetGadgetText(#G_OutputPath,outputFilePath)
  selectedRunSeed = 81239456
  UpdateDerivedInfo()
  RunToEnd()
  Verify(Bool(totalSamplesWritten = 2000013),"paired count")
  Verify(Bool(GetExtensionPart(SelectedOutputPath())=GetExtensionPart(outputFilePath)),"next output format")
  Define savedMean.d = deviationStatsMean, savedPeak.d = deviationStatsMaxValue
  issue = ReadDeviationFile(outputFilePath)
  Verify(Bool(issue = "" And deviationStatsCount = 2000013 And deviationStatsMaxValue = savedPeak And Abs(deviationStatsMean - savedMean) < 0.000001),"round trip " + issue)
Next
; Verify raw data at an even size near the default and at the long-run benchmark.
For k=1 To 2
  n = Val(StringField("350758|100873860",k,"|"))
  SetGadgetText(#G_Flips,Str(n))
  SetGadgetText(#G_FlipGoal,FlipText(100003,n))
  For i=1 To 2
    outputFilePath = GetCurrentDirectory() + "even" + Str(k) + StringField(".cfdata|.data",i,"|")
    SetGadgetText(#G_OutputPath,outputFilePath)
    selectedRunSeed = 31242007
    UpdateDerivedInfo()
    RunToEnd()
    Verify(Bool(totalSamplesWritten = 100003),"even sample count")
  Next
  Verify(Bool(FindString(GetGadgetText(#G_Log),".data stored every deviation exactly.")>0),"even raw summary")
  savedPeak = deviationStatsMaxValue
  savedMean = deviationStatsMean
  issue = ReadDeviationFile(outputFilePath)
  Verify(Bool(issue="" And savedPeak=deviationStatsMaxValue And Abs(savedMean-deviationStatsMean)<0.000001),"even raw reload")
Next
SetGadgetText(#G_Flips,"350757")
SetGadgetText(#G_CustomThreads,"8")
SetGadgetText(#G_FlipGoal,FlipText(100000000,350757))
SetGadgetText(#G_OutputPath, GetCurrentDirectory() + "stopped.cfpack")
UpdateDerivedInfo()
RunToEnd(50)
Verify(Bool(totalSamplesWritten < 100000000 And ReadDeviationFile(outputFilePath) = "" And deviationStatsCount = totalSamplesWritten), "packed early stop")
fakeFat = 2
SetGadgetState(#G_PlanMode, #PlanDuration)
SetGadgetState(#G_Unit, 0)
SetGadgetText(#G_Duration, "60")
SetGadgetText(#G_OutputPath, GetCurrentDirectory() + "limit.cfpack")
RefreshPlanControls()
UpdateDerivedInfo()
RunToEnd()
Verify(Bool(Not timerFinished And totalSamplesWritten = 20013 And FileSize("limit.cfpack") = 45054), "hard clock limit")
Verify(Bool(ReadDeviationFile("limit.cfpack") = "" And deviationStatsCount = 20013), "clock reload")
PrintN("Timed compact run stopped at the exact byte limit")
SetGadgetText(#G_OutputPath, GetCurrentDirectory() + "limit.cfcomp")
UpdateDerivedInfo()
RunToEnd()
Verify(Bool(totalSamplesWritten=OutputCapacity(45054,#Adaptive,350757) And FileSize("limit.cfcomp")<=45054),"adaptive clock limit")
Verify(Bool(ReadDeviationFile("limit.cfcomp")="" And deviationStatsCount=totalSamplesWritten),"adaptive clock reload")
PrintN("Adaptive clock limit passed")
ShutdownWorkerPool()
CloseWindow(#WinMain)
PrintN("PASS")
'''


def unpack_compact(raw):
    """Independent Python reader. Compare every value, including the half step."""
    magic, n, total = struct.unpack_from('<8sQQ', raw)
    assert magic in (b'CFRICE1\0', b'CFPACK1\0')
    pos = 24
    full = max(1, (n // 2).bit_length())
    for start in range(0, total, 1024):
        count = min(1024, total - start)
        if magic == b'CFPACK1\0':
            tag = 128 + full
        else:
            tag = raw[pos]
            pos += 1
        k = tag & 127
        mask = (1 << k) - 1
        buf = used = 0
        for _ in range(count):
            while used < 32 and pos < len(raw):
                buf |= raw[pos] << used
                pos += 1
                used += 8
            q = 0
            if tag < 128:
                assert buf, 'missing unary terminator'
                q = (buf & -buf).bit_length() - 1
                buf >>= q+1
                used -= q+1
            assert used >= k
            whole = (q << k) | (buf & mask)
            assert whole <= n//2
            yield 2 * whole + n % 2
            buf >>= k
            used -= k
        pos -= used // 8
        assert not buf & ((1 << (used % 8))-1)
    assert pos == len(raw)


def unpack_words(raw):
    magic, n, total = struct.unpack_from('<8sQQ', raw)
    assert magic == b'CFWORD1\0'
    pos = 24
    for _ in range(total):
        whole, = struct.unpack_from('<H', raw, pos)
        pos += 2
        if whole == 65535:
            whole, = struct.unpack_from('<I', raw, pos)
            pos += 4
            assert whole >= 65535
        yield whole * 2 + n % 2
    assert pos == len(raw)


def raw_limit_risk(n):
    """Two-sided binomial tail, then the chance of any clipped word.
    Work relative to the central mass to avoid factorials and cancellation.
    Successive ratios decrease, so the uncounted tail is bounded by a
    geometric series. The remaining relative mass is below 1e-64.
    """
    from decimal import Decimal, localcontext
    assert n % 2 == 0
    with localcontext() as ctx:
        ctx.prec = 80
        m = n // 2
        total = weight = Decimal(1)
        tail = Decimal(0)
        for d in range(1, m + 1):
            weight = weight * (m - d + 1) / (m + d)
            total += 2 * weight
            if d >= 65536:
                tail += 2 * weight
                if weight < Decimal('1e-70'):
                    break
        trials = 5_000_000_000 * 31_557_600 * 1_000_000_000
        return 1 - (1 - tail / total)**trials


def main():
    import sys
    from decimal import Decimal
    risk = raw_limit_risk(100_000_000)
    assert Decimal('4.73e-13') < risk < Decimal('4.74e-13')
    assert raw_limit_risk(100_873_860) < Decimal('1e-12') < raw_limit_risk(100_873_862)
    print(f'Raw 16-bit, 100 million flips, 5 billion years at 1 billion samples/s: {risk:.8E}')
    with TemporaryDirectory() as folder:
        root = Path(folder)
        before = b'previous file'
        (root / 'preserve.cfdata').write_bytes(before)
        for i, (n, count, data) in enumerate([(7, 1, b'\xf0'), (9, 1, b'\x07'),
                                              (350757, 2, b'abc'), (7, 0, b'')], 1):
            (root / f'invalid{i}.cfpack').write_bytes(struct.pack('<8sQQ', b'CFPACK1', n, count) + data)
        for i, data in enumerate([b'\x00\x00', b'\x80\x01', b'\x93\x00', b'\x81\x82',
                                  b'\x81\x00\xab', b'\x92\xff\xff\x03',
                                  b'\xff\xff', b'\xff\xff\x03\x00\x00\x00', b'\x01'], 1):
            ext, magic = ('cfcomp', b'CFRICE1') if i <= 6 else ('cf16', b'CFWORD1')
            (root / f'bad{i}.{ext}').write_bytes(struct.pack('<8sQQ', magic, 350757, 1) + data)
        out = execute(build(source(), root, 'save'), *sys.argv[1:], timeout=75)
        print(out)
        assert out.endswith('PASS') and (root / 'preserve.cfdata').read_bytes() == before
        for k in range(1, 33):
            raw = (root / f'width{k}.cfpack').read_bytes()
            magic, n, size = struct.unpack_from('<8sQQ', raw)
            assert (magic, size) == (b'CFPACK1\0', 97)
            bits = max(1, (n // 2).bit_length())
            expected = [i * 15485863 % (n // 2 + 1) for i in range(96)] + [n // 2]
            assert int.from_bytes(raw[24:], 'little') == sum(x << (i*bits) for i, x in enumerate(expected)), k
        for k in (1, 2):
            direct = (root / f'even{k}.data').read_bytes()
            exact = (root / f'even{k}.cfdata').read_bytes()
            assert len(direct) == 2 * 100_003
            for (word,), (twice,) in zip(struct.iter_unpack('<H', direct),
                                         struct.iter_unpack('<I', exact[16:]), strict=True):
                assert 2 * word == twice
            with (root / f'even{k}.data').open('rb') as f:
                f.seek(2 * (1000 - 1))
                value, = struct.unpack('<H', f.read(2))
            assert value * 2 == struct.unpack_from('<I', exact, 16 + 4 * 999)[0]
        print('Raw .data matched all 200,006 even-sample distances and direct seeks.')
        packed = (root / 'paired.cfcomp').read_bytes()
        base = (root / 'paired.cfdata').read_bytes()
        words = (root / 'paired.cf16').read_bytes()
        assert len(packed) < 10 * 2000013 // 8 and len(base) == 16 + 4*2000013
        assert len(words) == 24 + 2*2000013
        assert struct.unpack_from('<8sQQ', packed) == (b'CFRICE1\0', 350757, 2000013)
        values = struct.iter_unpack('<I', base[16:])
        for i, ((value,), a, w) in enumerate(zip(values, unpack_compact(packed), unpack_words(words), strict=True)):
            assert value == a == w, (i, value, a, w)
        for k, n in enumerate([350757, 350758, 2147483647, 2147483646, 3], 1):
            raw = (root / f'extreme{k}.cfcomp').read_bytes()
            direct = (root / f'extreme{k}.cf16').read_bytes()
            expected = [0]*1024 + [65534,65535,65536] + [i%4 for i in range(3,1024)] + [n//2]
            expected = [2*min(x,n//2)+n%2 for x in expected]
            assert expected == list(unpack_compact(raw)) == list(unpack_words(direct))
        print(f'All 2,000,013 stored values matched. Exact {len(base):,} bytes, compact {len(packed):,} bytes, 16-bit {len(words):,} bytes.')


if __name__ == '__main__':
    main()
