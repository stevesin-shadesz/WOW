# AutoSellGear

A World of Warcraft addon that sells old gear for you when you open a vendor.

It sells weapons and armor below an item level cutoff you choose, with separate cutoffs for soulbound, Bind-on-Equip and Warbound gear.

## Install

Download this repository (Code → Download ZIP), unzip it, and put the folder in:

```
World of Warcraft/_retail_/Interface/AddOns/AutoSellGear
```

The folder must be named `AutoSellGear` and contain `AutoSellGear.toc` directly.

## Use

Open the options window with `/asg`, the addon button by the minimap, or Esc → Options → AddOns → AutoSellGear.

- **Soulbound cutoff:** soulbound gear below this item level is sold (default 311).
- **BoE** and **Warbound:** off by default. Turn each on and set its own cutoff.
- **Highest quality to sell:** Poor up to Epic. Legendary, artifact and heirloom items are never sold.
- **Will be sold:** a live preview of what would be sold. Click an item to add it to the keep list.
- **Keep list:** items that are never sold. Click one to remove it.

Hold **Shift** while opening a vendor to skip auto-selling once.

It never sells items in an equipment set, cosmetic items, shirts, tabards, bags, profession gear or fishing poles.

The vendor's buyback tab only holds your last 12 sales.

## Slash commands

| Command | What it does |
|---|---|
| `/asg` | Open or close the settings window |
| `/asg settings` | Open the settings window (also `/asg config`, `/asg options`) |
| `/asg help` | List all commands |
| `/asg toggle` | Turn auto-selling on or off and show the new state |
| `/asg status` | Show every setting and whether it's on or off |
| `/asg on` / `/asg off` | Turn auto-selling on or off |
| `/asg ilvl <n>` | Soulbound cutoff |
| `/asg boe` / `/asg boeilvl <n>` | Turn BoE selling on or off / set its cutoff |
| `/asg warbound` / `/asg warilvl <n>` | Turn Warbound selling on or off / set its cutoff |
| `/asg quality <0-4>` | Highest quality to sell |
| `/asg list` | Preview what would be sold |
| `/asg sell` | Sell now, while a vendor is open |
| `/asg keep <item>` / `/asg unkeep <item>` | Add to or remove from the keep list (shift-click the item) |
| `/asg verbose` | Turn per-item chat messages on or off |
