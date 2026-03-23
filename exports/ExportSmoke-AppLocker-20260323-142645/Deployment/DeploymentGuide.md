# Assignment target vs enforcement scope

- Assignment target is the Intune or AD/GPO scope that receives the policy.
- Enforcement scope is what the OS actually enforces after the policy reaches the endpoint.
- AppLocker can scope individual rules to specific users or groups, but the AppLocker policy is still delivered to the computer.
- WDAC/App Control for Business is enforced device-wide. User-group style selective enforcement is not supported by WDAC in the same way AppLocker supports it.

# Intune deployment

1. Create an Intune custom profile for Windows 10/11 or use Settings Catalog/AppLocker CSP where available.
2. Import the exported AppLocker XML.
3. Assign the Intune profile to device groups. The rule-level user/group filtering occurs inside the AppLocker XML by SID.
4. Start with AuditOnly. Review AppLocker event logs and this tool's blocked-app report before switching to Enforce.

Practical targeting note:
AppLocker user/group behavior works inside the XML rules. Intune assignment still targets devices, not users, for the underlying policy object.

# Active Directory / GPO deployment

1. Import the AppLocker XML into a test GPO using AppLocker policy management or Set-AppLockerPolicy -XmlPolicy <file> -Merge.
2. Link the GPO to a pilot OU or use security filtering/WMI filters as appropriate.
3. Remember that the GPO is computer-scoped, while AppLocker rules can still target user/group SIDs internally.
4. Validate AppIDSvc service behavior and collect AppLocker event log data before enforced rollout.

# Rollback and safety

- Keep a copy of the previous XML/CIP artifacts before replacing them.
- Pilot deny-heavy policies first.
- For WDAC, maintain an emergency recovery workflow and alternate admin access path before enforced rollout.
- For AppLocker, keep the Application Identity service configuration under change control and review event logs before moving from AuditOnly to Enforce.
