# WoW MaxDPS rotations (Midnight)

## Modified MaxDPS class modules (in use)
Copy over the files of the same name in `World of Warcraft\_retail_\Interface\AddOns\`, then `/reload`.
Turn OFF the matching custom rotation in /maxdps -> Custom Rotations. Re-copy after MaxDps_Rogue / MaxDps_Shaman / MaxDps_Hunter updates.

- `MaxDps_Rogue/Specialization/Subtlety.lua` - Subtlety Rogue. Commands: `/run MaxDps.SubDebug()`, `SubTargets(n)`, `SubBoss(true|false|nil)`, `SubDummyMode()`, `SubEncounter()` (per-boss rules: `ENCOUNTERS` table at the top)
- `MaxDps_Shaman/Specialization/Elemental.lua` - Elemental Shaman. Commands: `/run MaxDps.EleDebug()`, `EleTargets(n)`, `EleBoss(true|false|nil)`, `EleDummyMode()`, `EleEncounter()` (per-boss rules: `ENCOUNTERS` table at the top)
- `MaxDps_Hunter/Specialization/Marksmanship.lua` - Marksmanship Hunter (Sentinel). Commands: `/run MaxDps.MMDebug()`, `MMTargets(n)`, `MMMode("st"|"cleave"|"trick"|nil)`, `MMDummyMode()`
- `*.original.lua` - the unmodified MaxDPS versions, to switch back.

## DPSChat addon
`DPSChat/` - sends MaxDPS messages to a chat tab named "DPS". Copy the folder into `Interface\AddOns\`.

## Old custom rotations (no longer used)
`CustomRotations/` - the earlier MaxDPS custom-rotation versions, kept for reference. Keep them disabled.

## Experimental (not installed)
- `Experimental/Elemental_SpenderToggle.lua` - the Elemental module plus a spender toggle:
  `/run MaxDps.EleSpender()` cycles auto / Earthquake only / Elemental Blast only.
  To try it, rename it to `Elemental.lua` and put it in place of the working one (keep a copy of that).
