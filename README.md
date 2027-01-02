# WoW MaxDPS rotations (Midnight)

## Modified MaxDPS class modules (in use)
Copy over the files of the same name in `World of Warcraft\_retail_\Interface\AddOns\`, then `/reload`.
Turn OFF the matching custom rotation in /maxdps -> Custom Rotations. Re-copy after MaxDps_Rogue / MaxDps_Shaman / MaxDps_Hunter / MaxDps_Paladin / MaxDps_Druid / MaxDps_Warrior / MaxDps_DemonHunter updates.

- `MaxDps_Rogue/Specialization/Assassination.lua` - Assassination Rogue (Fatebound). Commands: `/run MaxDps.AssaDebug()`, `AssaTargets(n)`, `AssaBoss(true|false|nil)`, `AssaDummyMode()`
- `MaxDps_Rogue/Specialization/Subtlety.lua` - Subtlety Rogue. Commands: `/run MaxDps.SubDebug()`, `SubTargets(n)`, `SubBoss(true|false|nil)`, `SubDummyMode()`, `SubEncounter()` (per-boss rules: `ENCOUNTERS` table at the top)
- `MaxDps_Shaman/Specialization/Elemental.lua` - Elemental Shaman. Commands: `/run MaxDps.EleDebug()`, `EleTargets(n)`, `EleBoss(true|false|nil)`, `EleDummyMode()`, `EleEncounter()` (per-boss rules: `ENCOUNTERS` table at the top)
- `MaxDps_Hunter/Specialization/Marksmanship.lua` - Marksmanship Hunter (Sentinel). Commands: `/run MaxDps.MMDebug()`, `MMTargets(n)`, `MMMode("st"|"cleave"|"trick"|nil)`, `MMDummyMode()`
- `MaxDps_Hunter/Specialization/Beastmastery.lua` - Beast Mastery Hunter. Commands: `/run MaxDps.BMDebug()`, `BMTargets(n)`, `BMBoss(true|false|nil)`, `BMDummyMode()`, `BMEncounter()`
- `MaxDps_Druid/Specialization/Guardian.lua` - Guardian Druid. Commands: `/run MaxDps.GuardDebug()`, `GuardTargets(n)`, `GuardBoss(true|false|nil)`, `GuardDummyMode()`, `GuardEncounter()`
- `MaxDps_Druid/Specialization/Feral.lua` - Feral Druid. Commands: `/run MaxDps.FeralDebug()`, `FeralTargets(n)`, `FeralBoss(true|false|nil)`, `FeralDummyMode()`, `FeralEncounter()`
- `MaxDps_Warrior/Specialization/Arms.lua` - Arms Warrior (Icy Veins guide + top M+ Slayer logs). Commands: `/run MaxDps.ArmsDebug()`, `ArmsTargets(n)`, `ArmsBoss(true|false|nil)`, `ArmsDummyMode()`, `ArmsEncounter()`
- `MaxDps_Warrior/Specialization/Fury.lua` - Fury Warrior (SimulationCraft Midnight priority + top M+ Slayer and Mountain Thane logs; hero tree picked from your talents). Commands: `/run MaxDps.FuryDebug()`, `FuryTargets(n)`, `FuryBoss(true|false|nil)`, `FuryDummyMode()`, `FuryEncounter()`, `FuryBuild("slayer"|"thane"|nil)`
- `MaxDps_DemonHunter/Specialization/Havoc.lua` - Havoc Demon Hunter (Icy Veins guide for both hero trees + top M+ Aldrachi Reaver logs; hero tree picked from your talents). Commands: `/run MaxDps.HavocDebug()`, `HavocTargets(n)`, `HavocBoss(true|false|nil)`, `HavocDummyMode()`, `HavocEncounter()`, `HavocBuild("reaver"|"felscarred"|nil)`
- `MaxDps_DemonHunter/Specialization/Devourer.lua` - Devourer Demon Hunter (SimulationCraft Midnight priority + top M+ Voidscarred and Annihilator logs; hero tree picked from your talents). Commands: `/run MaxDps.DevourerDebug()`, `DevourerTargets(n)`, `DevourerBoss(true|false|nil)`, `DevourerDummyMode()`, `DevourerEncounter()`, `DevourerBuild("voidscarred"|"annihilator"|nil)`
- `MaxDps_Paladin/Specialization/Retribution.lua` - Retribution Paladin. Commands: `/run MaxDps.RetDebug()`, `RetTargets(n)`, `RetBoss(true|false|nil)`, `RetDummyMode()`, `RetEncounter()` (per-boss rules: `ENCOUNTERS` table at the top)
- `*.original.lua` - the unmodified MaxDPS versions, to switch back.

## DPSChat addon
`DPSChat/` - sends MaxDPS messages to a chat tab named "DPS". Copy the folder into `Interface\AddOns\`.

## HolyPaladinAssist addon
`HolyPaladinAssist/` - shows Holy Paladin cooldowns as separate icons that glow when ready and grey out with a countdown while on cooldown. Each spell has its own position, size and settings, and you can add your own spells by ID or name. Copy the folder into `Interface\AddOns\`, then `/reload`. `/hpa` opens options, `/hpa test` / `/hpa stop` to preview, `/hpa unlock` / `/hpa lock` to place icons, `/hpa help` for commands. See `HolyPaladinAssist/README.md`.

## AutoSellGear addon
`AutoSellGear/` - sells gear below an item level cutoff when you open a vendor, with separate cutoffs for soulbound, BoE and Warbound gear, a preview of what will be sold, and a keep list. Copy the folder into `Interface\AddOns\`, then `/reload`. `/asg` opens options, `/asg help` for commands. Hold Shift when opening a vendor to skip selling once. See `AutoSellGear/README.md`.

## Old custom rotations (no longer used)
`CustomRotations/` - the earlier MaxDPS custom-rotation versions, kept for reference. Keep them disabled.

## Experimental (not installed)
- `Experimental/Elemental_SpenderToggle.lua` - the Elemental module plus a spender toggle:
  `/run MaxDps.EleSpender()` cycles auto / Earthquake only / Elemental Blast only.
  To try it, rename it to `Elemental.lua` and put it in place of the working one (keep a copy of that).

## One folder for everything: MaxDps_CustomRotations (recommended)

All modified rotations in a single addon folder. The stock `MaxDps_<Class>` addons stay untouched, so MaxDps updates can't overwrite your rotations.

1. Copy the `MaxDps_CustomRotations` folder into `Interface\AddOns\`.
2. `/reload` (make sure "MaxDps Custom Rotations" is enabled in the AddOns list).

When MaxDps loads a class module, the rotations for that class are installed from this folder in place of the stock ones. Chat confirms it ("MaxDps Custom Rotations installed Rogue Subtlety" / "active: custom Rogue Subtlety rotation"), and `/run MaxDps.CustomStatus()` shows at any time whether the custom rotation for your current spec is running. Specs covered: Assassination and Subtlety Rogue, Elemental Shaman, Marksmanship and Beast Mastery Hunter, Retribution Paladin, Guardian and Feral Druid, Arms and Fury Warrior, Havoc and Devourer Demon Hunter. All macros and `/run MaxDps.<Spec>...` commands work the same.

The folder is generated from the files under `MaxDps_<Class>/Specialization/` by `python3 tools/build_custom_addon.py`; edit those, then rebuild. (Copying the single files into the class folders still works too.)

## Automatic updates with WowUp

Every change to `MaxDps_CustomRotations` on `main` publishes a new GitHub release with the addon zip (see `.github/workflows/release-addon.yml`).

1. In WowUp (retail), choose **Get Addons → Install from URL**.
2. Paste `https://github.com/stevesin-shadesz/WOW` and install.
3. From then on, WowUp shows an update whenever a new release is out (or auto-updates if you turn that on for the addon). `/reload` after updating.

Releases: https://github.com/stevesin-shadesz/WOW/releases

## Single target / AoE toggle macro for trash pulls (all modules)

```
/run if not MaxDps.ToggleMode then MaxDps:InitRotations(true) end if MaxDps.ToggleMode then MaxDps.ToggleMode() end
```

With MaxDps's "Enable on combat" option on, the class module only loads at your first pull after login or `/reload`; this macro loads it first if needed. With that option off, the short `/run MaxDps.ToggleMode()` also works.

(The older `/run MaxDps.ToggleMode(IsShiftKeyDown())` still works, but a keybind that includes Shift then always resets to automatic.)

- Click: flips to the opposite of what the rotation is doing now.
  - On AoE (2+ targets; 3+ for Marksmanship and Beast Mastery): forces single target.
  - On single target: forces AoE.
- Press again: back to the automatic target count. A second press within 0.25s is ignored (some keybinds fire macros twice).
- The forced mode clears when combat ends, so every pull starts automatic.
- Toggle messages show only in a chat tab named **DPS** (any letter case). Without that tab they go to the normal MaxDps chat line.
- The mode also shows briefly in yellow near the top-centre of the screen, in its own frame. Set `TOGGLE_SCREEN_TEXT = false` in the module to turn that off.
- Trash pulls only: in a boss fight (between the game's encounter start and end, a boss frame up, or a boss target) pressing it does nothing, and the boss / per-boss rules apply.
- A boss fight starting also clears any mode you forced on trash (e.g. a chain pull into the boss), so it never carries into the boss or comes back after it.
- Not switching? Run `/run MaxDps.ToggleStatus()`: it shows the mode, whether the boss check is blocking it and why, the counted targets, and what your last press did. This is a status command only; it does not switch the mode.
- Target count: it uses the highest count seen in the last 0.5s (`COUNT_SMOOTH`) so nameplate flicker doesn't bounce the rotation, but when a counted mob dies the count drops on the next update.
- Every switch between single target, AoE and boss mode is shown as yellow text on screen (the same text as the toggle macro) as well as in the DPS chat tab. Set `SCREEN_SWITCH = false` in a rotation's CFG to turn the on-screen text off.
- Forced AoE counts the fight as at least 2 targets (Rogue, Paladin, Guardian, Feral, Fury, Devourer) or 3 (Elemental, Marksmanship, Beast Mastery, Arms, Havoc). If more enemies are counted, the real number is used.
