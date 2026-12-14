# HolyPaladinAssist

Shows your Holy Paladin cooldowns as separate icons you can place anywhere. An icon glows when its cooldown is ready and turns grey with a countdown swipe while it's on cooldown. Every spell has its own position, size and settings. Spells you haven't talented are hidden automatically, and the addon only shows while you're in Holy spec.

## Install
Copy the `HolyPaladinAssist` folder into `World of Warcraft\_retail_\Interface\AddOns\` and restart the game or type `/reload`.

## Setting it up
1. `/hpa` opens the options. It's also in the minimap addon menu.
2. Click **Test all** to show every spell, then **Unlock to move**.
3. Drag each icon where you want it. Right-click an icon (or click **Edit** in the spell list) for that spell's own settings:
   - track it or not
   - lock its position
   - exact X / Y position
   - icon size and cooldown transparency
   - glow, sound, only show when ready, only show in combat, grey out
4. Click **Lock positions** and **Stop test** when you're done.

The **General** settings apply to every spell at once. Changing one there overwrites that setting on every spell; **Use General settings** in a spell's window makes it follow General again.

To track a spell that isn't in the list (a racial, a trinket spell, another talent), type its spell ID or name under **Add a spell**, or use `/hpa add <ID or name>`.

## Commands
- `/hpa` - options
- `/hpa unlock`, `/hpa lock` - move icons / lock their positions
- `/hpa test`, `/hpa stop` - show every spell with fake cooldowns / stop
- `/hpa add <spell>`, `/hpa remove <spell>` - add or remove your own spells
- `/hpa edit <spell>` - one spell's settings
- `/hpa toggle <spell>` - track or untrack a spell
- `/hpa size <n>`, `/hpa scale <n>` - for every icon
- `/hpa reset` - put all icons back in a row
- `/hpa list` - list spells and their IDs

## Tracked by default
Avenging Wrath / Avenging Crusader, Aura Mastery, Divine Toll, Tyr's Deliverance, Daybreak, Divine Favor, Hand of Divinity, Beacon of Virtue, Blessing of the Seasons, Lay on Hands, Blessing of Sacrifice, Blessing of Protection, Divine Shield, Divine Protection.

Holy Shock, Barrier of Faith, Light's Hammer, Holy Prism, Blessing of Freedom, Hammer of Justice, Blinding Light, Rebuke and Cleanse can be turned on in the spell list. The built-in list is in `Spells.lua`.
