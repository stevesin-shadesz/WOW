# HolyPaladinAssist

A row of icons showing your Holy Paladin cooldowns. Icons glow when the cooldown is ready and turn grey with a countdown swipe while it's on cooldown. Spells you haven't talented are hidden automatically. The addon only shows while you're in Holy spec.

## Install
Copy the `HolyPaladinAssist` folder into `World of Warcraft\_retail_\Interface\AddOns\` and restart the game or type `/reload`.

## Usage
- `/hpa` opens the options window. It's also in the minimap addon menu.
- `/hpa unlock`: drag the icons where you want them, then `/hpa lock`.
- `/hpa test`: shows every icon with fake cooldowns for 30 seconds.
- `/hpa help`: lists all commands.

## Tracked by default
Avenging Wrath / Avenging Crusader, Aura Mastery, Divine Toll, Tyr's Deliverance, Daybreak, Divine Favor, Hand of Divinity, Beacon of Virtue, Blessing of the Seasons, Lay on Hands, Blessing of Sacrifice, Blessing of Protection, Divine Shield, Divine Protection.

You can turn on Holy Shock, Barrier of Faith, Light's Hammer, Holy Prism, Blessing of Freedom, Hammer of Justice, Blinding Light, Rebuke and Cleanse in the options window.

To add a spell, add a line in `Spells.lua`.
