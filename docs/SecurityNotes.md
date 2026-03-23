# Known Limitations and Security Notes

## Discovery boundaries

The tool discovers from practical enterprise sources:

- Registry uninstall entries
- Executable files in common program directories
- Start Menu shortcut targets
- Packaged apps via `Get-AppxPackage` where available
- Scripts, installers, DLLs, and other file types relevant to AppLocker/WDAC scope

It cannot guarantee complete coverage of:

- Transient binaries
- Files dropped and removed between scans
- User-created portable tools outside scanned roots
- Dynamically unpacked payloads
- Network-delivered binaries
- Dependency chains that only appear at runtime

## Rule identity order

The tool prefers:

1. Publisher / signer
2. Hash
3. Path

Reasoning:

- Publisher rules are usually the most maintainable when signatures are trustworthy.
- Hash rules are reliable for unsigned single binaries but require updates when the file changes.
- Path rules are portable only when the path is stable and non-user-specific; they are the last resort.

## AppLocker notes

- Rule-level user/group scoping is supported.
- The overall policy still arrives at the device as computer policy.
- Allow-list mode should start in AuditOnly.

## WDAC notes

- WDAC is machine-wide.
- Deny-list mode is the safer starting point for this tool because it can merge with an allow baseline.
- Strict allow-list mode requires a known base policy and careful dependency validation.

## Rollback

- Preserve prior policy versions.
- Use pilot groups or pilot OUs.
- Keep recovery access and break-glass workflows defined before enforcing WDAC broadly.
