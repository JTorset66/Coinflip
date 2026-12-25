# Coinflip signing policy

John Torset commits, reviews and approves release signing. Update these roles when the team changes. Release maintainers use MFA on GitHub and the signing platform.

SignPath onboarding is pending. Releases may be unsigned or use a separate trusted certificate controlled by the maintainer. The following credit applies once SignPath signs a release.

Free code signing provided by [SignPath.io](https://about.signpath.io), certificate by [SignPath Foundation](https://signpath.org).

## Release controls

- Build from reviewed source in the [public repository](https://github.com/JTorset66/Coinflip), default branch `main`. Review application code, build scripts, installer and workflow together.
- Approve only the reviewed revision matching the intended `v*` release tag. Match binary names to its embedded version.
- Prefer the controlled Windows workflow with PureBasic and Inno Setup. An equivalent controlled maintainer build is acceptable.
- Sign only Coinflip binaries intended for publication. Never re-sign upstream executables or DLLs as Coinflip.
- Package only release files and documented dependencies. Include the README, manual, licence and third-party notices.

## Privacy and installation

Coinflip does not transfer information to other networked systems unless specifically requested by the user or the person installing or operating it.

Exclude malware, unwanted software and security bypasses. Explain system changes and provide uninstall support. Adding startup entries, tray behaviour or Start Menu shortcuts requires prior updates to the documentation and release checklist.
