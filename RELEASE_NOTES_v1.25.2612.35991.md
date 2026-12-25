# Coinflip v1.25.2612.35991

Windows x64 · PureBasic 6.50

## Downloads

- [**Setup**](https://github.com/JTorset66/Coinflip/releases/download/v1.25.2612.35991/Coinflip_V1.25.2612.35991_Setup.exe) installs Coinflip, the desktop shortcut, manual and 350,757 flips study. Save open logs before upgrading.
- [**Portable ZIP**](https://github.com/JTorset66/Coinflip/releases/download/v1.25.2612.35991/Coinflip_V1.25.2612.35991_Portable.zip) includes the program and documents. Extract the folder before you run Coinflip.
- [**Standalone EXE**](https://github.com/JTorset66/Coinflip/releases/download/v1.25.2612.35991/Coinflip_V1.25.2612.35991.exe) contains just the program.

The Windows executables are unsigned. Each download has a matching SHA-256 file.

## What changed since V1.24.2612.35572

- **Simulation** · Binomial now starts with BTPE x64 assembly. Use Seed to repeat a fixed workload with the same method and worker settings, including Buffered RandomData. BTPE, BTRD and CPython use new random inputs, so seeds from earlier builds can give different results.
- **Rare events** · The log gives the chance of a threshold hit in one sample and in the completed run, the average wait and the time to a 50% chance. These estimates assume independent fair flips. CLT defaults to K = 32 and can greatly underestimate rare events. Use BTPE or Bit-Exact for those runs.
- **Saved samples** · The default `.cfcomp` chooses between fixed and adaptive lossless packing. `.cf16` stores whole distances in 16-bit words with an extension for large values. Both preserve half steps. Coinflip checks the destination and available disk space before and during a save.
- **Compare speeds** · Filter and sort measurements, remove individual rows or clear the list. Undo and Redo work while the window is open. Clearing the list keeps the time estimates.
- **Graph and controls** · With Live graph off, the faded chart and statistics update when the run ends or you press Stop. Scroll over the log to read it. At either end, scrolling continues in the main window if there is room. Dropdowns change by clicking a choice.
- **Themes** · Follow Windows automatically or select Windows Light, Windows Dark or one of six fixed colours.

[User manual](https://github.com/JTorset66/Coinflip/blob/v1.25.2612.35991/USER_MANUAL.txt) · [Previous release](https://github.com/JTorset66/Coinflip/releases/tag/v1.24.2612.35572)

## SHA-256

| Download | SHA-256 |
| --- | --- |
| [Coinflip_V1.25.2612.35991_Setup.exe](https://github.com/JTorset66/Coinflip/releases/download/v1.25.2612.35991/Coinflip_V1.25.2612.35991_Setup.exe) | `57f5047ef9b4a3ce372b1e52a09e3fe93cb1ffcdaaf567a4ebd7d311fef3824a` |
| [Coinflip_V1.25.2612.35991_Portable.zip](https://github.com/JTorset66/Coinflip/releases/download/v1.25.2612.35991/Coinflip_V1.25.2612.35991_Portable.zip) | `d24c9bc01786ea118e6f3b91ab1f35dc50b5adf551fccd826eea5e70aeb31fd2` |
| [Coinflip_V1.25.2612.35991.exe](https://github.com/JTorset66/Coinflip/releases/download/v1.25.2612.35991/Coinflip_V1.25.2612.35991.exe) | `a8f83e03460707ab37f3d8bae5334d91f06d5722c5d934f80415cb244a171243` |
