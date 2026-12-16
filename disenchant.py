"""Classic disenchant table, the one copy the Python scripts use.

Verified on Forever: blues at item level 41+ (Wowhead Forever "disenchanted from" lists) and epics at
61-65 (one Nexus Crystal). Everything else is Classic, unverified on Forever.

It mirrors the addon's table in addon/KiwiFarm/KiwiFarm.lua (the DE tiers), whose sources are:
greens and epics from the Classic "Disenchanting tables" page on warcraft.wiki.gg (checked
2026-12-15); blues at item level 41+ from Wowhead Forever's "disenchanted from" lists
(2026-12-11), lower blues from the Classic table. tests/test_python.py checks that both copies agree.
Epics at item level 61-65 give one Nexus Crystal on Forever, not Classic's 1-2: Wowhead Forever's
"disenchants into" tab for Ironfeather Leggings (ilvl 61) shows 50 of 50 disenchants giving a
single Nexus Crystal (checked 2026-12-16).
The API has no disenchant data; this is game knowledge.

TABLE[quality] = (lowest item level, [(highest item level of the tier, armor, weapon or None)]),
each result (material name, chance, min qty, max qty). Items above the last tier use it.
"""

STRANGE, SOUL, VISION, DREAM, ILLUSION = ("Strange Dust", "Soul Dust", "Vision Dust",
                                          "Dream Dust", "Illusion Dust")
LMAGIC, GMAGIC = "Lesser Magic Essence", "Greater Magic Essence"
LASTRAL, GASTRAL = "Lesser Astral Essence", "Greater Astral Essence"
LMYSTIC, GMYSTIC = "Lesser Mystic Essence", "Greater Mystic Essence"
LNETHER, GNETHER = "Lesser Nether Essence", "Greater Nether Essence"
LETERNAL, GETERNAL = "Lesser Eternal Essence", "Greater Eternal Essence"
SGLIM, LGLIM = "Small Glimmering Shard", "Large Glimmering Shard"
SGLOW, LGLOW = "Small Glowing Shard", "Large Glowing Shard"
SRAD, LRAD = "Small Radiant Shard", "Large Radiant Shard"
SBRIL, LBRIL = "Small Brilliant Shard", "Large Brilliant Shard"
NEXUS = "Nexus Crystal"
SHARDS = [SGLIM, LGLIM, SGLOW, LGLOW, SRAD, LRAD, SBRIL, LBRIL, NEXUS]

TABLE = {
    "Uncommon": (5, [
        (15, [(STRANGE, .80, 1, 2), (LMAGIC, .20, 1, 2)],
             [(STRANGE, .20, 1, 2), (LMAGIC, .80, 1, 2)]),
        (20, [(STRANGE, .75, 2, 3), (GMAGIC, .20, 1, 2), (SGLIM, .05, 1, 1)],
             [(STRANGE, .20, 2, 3), (GMAGIC, .75, 1, 2), (SGLIM, .05, 1, 1)]),
        (25, [(STRANGE, .75, 4, 6), (LASTRAL, .15, 1, 2), (SGLIM, .10, 1, 1)],
             [(STRANGE, .15, 4, 6), (LASTRAL, .75, 1, 2), (SGLIM, .10, 1, 1)]),
        (30, [(SOUL, .75, 1, 2), (GASTRAL, .20, 1, 2), (LGLIM, .05, 1, 1)],
             [(SOUL, .20, 1, 2), (GASTRAL, .75, 1, 2), (LGLIM, .05, 1, 1)]),
        (35, [(SOUL, .75, 2, 5), (LMYSTIC, .20, 1, 2), (SGLOW, .05, 1, 1)],
             [(SOUL, .20, 2, 5), (LMYSTIC, .75, 1, 2), (SGLOW, .05, 1, 1)]),
        (40, [(VISION, .75, 1, 2), (GMYSTIC, .20, 1, 2), (LGLOW, .05, 1, 1)],
             [(VISION, .20, 1, 2), (GMYSTIC, .75, 1, 2), (LGLOW, .05, 1, 1)]),
        (45, [(VISION, .75, 2, 5), (LNETHER, .20, 1, 2), (SRAD, .05, 1, 1)],
             [(VISION, .20, 2, 5), (LNETHER, .75, 1, 2), (SRAD, .05, 1, 1)]),
        (50, [(DREAM, .75, 1, 2), (GNETHER, .20, 1, 2), (LRAD, .05, 1, 1)],
             [(DREAM, .20, 1, 2), (GNETHER, .75, 1, 2), (LRAD, .05, 1, 1)]),
        (55, [(DREAM, .75, 2, 5), (LETERNAL, .20, 1, 2), (SBRIL, .05, 1, 1)],
             [(DREAM, .22, 2, 5), (LETERNAL, .75, 1, 2), (SBRIL, .03, 1, 1)]),
        (60, [(ILLUSION, .75, 1, 2), (GETERNAL, .20, 1, 2), (LBRIL, .05, 1, 1)],
             [(ILLUSION, .22, 1, 2), (GETERNAL, .75, 1, 2), (LBRIL, .03, 1, 1)]),
        (65, [(ILLUSION, .75, 2, 5), (GETERNAL, .20, 2, 3), (LBRIL, .05, 1, 1)],
             [(ILLUSION, .22, 2, 5), (GETERNAL, .75, 2, 3), (LBRIL, .03, 1, 1)]),
    ]),
    "Rare": (1, [
        (25, [(SGLIM, 1, 1, 1)], None),
        (30, [(LGLIM, 1, 1, 1)], None),
        (35, [(SGLOW, 1, 1, 1)], None),
        (40, [(LGLOW, 1, 1, 1)], None),
        (45, [(SRAD, 1, 1, 1)], None),
        (50, [(LRAD, 1, 1, 1)], None),
        (55, [(SBRIL, 1, 1, 1)], None),
        (65, [(LBRIL, .987, 1, 1), (NEXUS, .013, 1, 1)], None),
    ]),
    "Epic": (1, [
        (45, [(SRAD, 1, 2, 4)], None),
        (50, [(LRAD, 1, 2, 4)], None),
        (55, [(SBRIL, 1, 2, 4)], None),
        (60, [(NEXUS, 1, 1, 1)], None),
        (65, [(NEXUS, 1, 1, 1)], None),   # Forever: 1, not Classic's 1-2 (see below)
    ]),
}


def results(quality, ilvl, weapon=False):
    """[(material, chance, mean qty)] for one disenchant, or None if not disenchantable."""
    low, tiers = TABLE.get(quality, (None, None))
    if tiers is None or ilvl is None or ilvl < low:
        return None
    tier = next((t for t in tiers if ilvl <= t[0]), tiers[-1])
    rows = tier[2] if weapon and tier[2] else tier[1]
    return [(m, p, (lo + hi) / 2) for m, p, lo, hi in rows]


def expected(quality, ilvl, weapon=False):
    """[(material, expected units per disenchant)] = chance x mean qty, or None."""
    r = results(quality, ilvl, weapon)
    return None if r is None else [(m, p * q) for m, p, q in r]


def value(quality, ilvl, weapon, price):
    """Expected value of one disenchant; price(material name) -> price per unit (or None = 0)."""
    e = expected(quality, ilvl, weapon)
    return None if e is None else sum(u * (price(m) or 0) for m, u in e)
