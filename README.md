# WoW MaxDPS rotations (Midnight)

## Modified MaxDPS class modules (in use)
Copy over the files of the same name in `World of Warcraft\_retail_\Interface\AddOns\`, then `/reload`.
Turn OFF the matching custom rotation in /maxdps -> Custom Rotations. Re-copy after MaxDps_Rogue / MaxDps_Shaman updates.

- `MaxDps_Rogue/Specialization/Subtlety.lua` - Subtlety Rogue. Commands: `/run MaxDps.SubDebug()`, `SubTargets(n)`, `SubBoss(true|false|nil)`, `SubDummyMode()`
- `MaxDps_Shaman/Specialization/Elemental.lua` - Elemental Shaman. Commands: `/run MaxDps.EleDebug()`, `EleTargets(n)`, `EleBoss(true|false|nil)`, `EleDummyMode()`, `EleSpender()` (cycles auto / Earthquake only / Elemental Blast only)
- `*.original.lua` - the unmodified MaxDPS versions, to switch back.

## DPSChat addon
`DPSChat/` - sends MaxDPS messages to a chat tab named "DPS". Copy the folder into `Interface\AddOns\`.

## Old custom rotations (no longer used)
`CustomRotations/` - the earlier MaxDPS custom-rotation versions, kept for reference. Keep them disabled.
