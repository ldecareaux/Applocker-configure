# Deployment Models

## Assignment target vs enforcement scope

- Assignment target means the Intune, GPO, OU, or security-filtered computer collection that receives the policy.
- Enforcement scope means what Windows actually enforces after the policy is on the endpoint.

## AppLocker

- Delivery model:
  - Device/computer policy through Intune or Group Policy.
- Enforcement model:
  - AppLocker rules can target a specific user or group SID.
- Practical consequence:
  - A shared device can receive one AppLocker policy, but only targeted users/groups are affected by selected rules.

### Intune guidance

1. Export the AppLocker XML from the tool.
2. Create the Intune configuration that carries the AppLocker policy XML.
3. Assign it to device groups.
4. Keep `AuditOnly` first.
5. Review AppLocker events and the exported blocked-app report.
6. Promote to enforced rollout only after pilot validation.

### AD/GPO guidance

1. Import the AppLocker XML into a pilot GPO.
2. Link to a pilot OU or use security filtering for device targeting.
3. Verify the `Application Identity` service plan.
4. Validate AppLocker event logs.
5. Expand to production OU scope after pilot success.

## WDAC / App Control for Business

- Delivery model:
  - Device-targeted Intune assignment or device-targeted enterprise rollout process.
- Enforcement model:
  - Machine-wide.
- Practical consequence:
  - If one user on the device is allowed to start a binary under WDAC, that is because the device policy allows it, not because a user-group exception exists.

### Intune guidance

1. Export the WDAC package.
2. If the current workstation did not produce XML/CIP directly, run the exported `Build-WDACPolicy.ps1` on a Windows authoring workstation with the Microsoft WDAC cmdlets.
3. Import/deploy the resulting XML or binary through the approved Intune WDAC/App Control process.
4. Assign only to device groups.
5. Start in audit or limited pilot scope.

### AD guidance

1. Build the deployable WDAC XML/CIP first.
2. Use the enterprise WDAC rollout process already approved in the environment.
3. Scope computers through OUs, security filtering, or the existing endpoint management channel.
4. Keep a rollback path and recovery method ready before enforced rollout.

## Safest practical deployment model

- If the requirement is user-group differentiated behavior on the same endpoint, use AppLocker.
- If the requirement is strong, device-wide application control, use WDAC.
- In mixed enterprises, a common practical model is:
  - AppLocker for user/group-sensitive cases.
  - WDAC for device security baselines and higher assurance control.
