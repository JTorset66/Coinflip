# SignPath Foundation application draft

**Coinflip** (`coinflip`) · Windows x64 · MIT · John Torset

Coinflip is a PureBasic desktop program for simulating fair flips, comparing heads counts with halfway and measuring throughput. It offers bit-level and binomial methods, live graphs and optional sample files.

## Why sign

Users download a Windows executable and installer. Trusted signing would let them check the publisher and detect changes to the binaries. The project is newly public and has limited external reputation.

## Evidence

- [Public source](https://github.com/JTorset66/Coinflip) and [published release with binaries and checksums](https://github.com/JTorset66/Coinflip/releases/tag/v1.12.2605.14177).
- [Signing and privacy policy](https://github.com/JTorset66/Coinflip/blob/main/CODE_SIGNING_POLICY.md) and [release checklist](https://github.com/JTorset66/Coinflip/blob/main/RELEASE_CHECKLIST.md). John Torset commits, reviews and approves signing.
- The application uses the MIT licence. No commercial dual licensing or proprietary maintainer components. See [notices](THIRD_PARTY_NOTICES.md) for the Apache 2.0 icon, public-domain generators and CC BY 4.0 paper.
- No telemetry or platform security bypasses. Network transfers require an explicit user or operator request.
- Setup offers the README, manual, licence and notices as readable text before installation. It creates a desktop shortcut and no Start Menu entry.

## Build and status

The self-hosted Windows workflow builds `Coinflip_V<version>.exe`, `Coinflip_V<version>_Setup.exe` and SHA-256 files from repository source. The referenced release was unsigned. SignPath approval, runner setup and integration are pending. Check the release and signing status before submitting.
