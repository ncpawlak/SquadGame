# Econ probe: before vs after the league-economy upgrades

Seed 64, 8 seasons (2026-2033), 19 AI clubs (the user's club is unmanaged and left out). Raw output: `econ_probe_before.txt`, `econ_probe_after.txt`; rerun with `tools/econ_probe.gd -- 64 8 <file>`.
"Before" = signing-bonus rules (1x yearly salary limit), AI deal structuring and release-to-afford. "After" adds: team-mode structure/years, fund forecast, contested-star price rise, TeamAppeal pull on his choice, counter structures, trade lock, bonus dead money.

| Season | Payroll avg (before / after) | Over the cap | Tax-line hits | AI bonus spend $M | Deals with a bonus | Avg years | Releases (core) |
|---|---|---|---|---|---|---|---|
| 2026 | 186.9 / 185.6 | 3 / 3 | 0 / 0 | 169.6 / 80.7 | 70% / 56% | 2.82 / 2.94 | 32(10) / 24(7) |
| 2027 | 188.1 / 191.9 | 3 / 5 | 0 / 0 | 141.5 / 71.1 | 67% / 60% | 2.69 / 2.82 | 25(17) / 24(5) |
| 2028 | 200.1 / 205.6 | 2 / 8 | 0 / 0 | 164.9 / 89.8 | 56% / 37% | 2.76 / 2.96 | 71(23) / 55(17) |
| 2029 | 217.7 / 226.2 | 3 / 6 | 0 / 1 | 158.1 / 75.6 | 40% / 26% | 2.96 / 3.14 | 70(14) / 63(15) |
| 2030 | 216.0 / 230.6 | 3 / 8 | 0 / 1 | 107.6 / 67.9 | 49% / 43% | 2.68 / 2.95 | 51(12) / 56(29) |
| 2031 | 220.4 / 226.2 | 2 / 6 | 0 / 0 | 147.5 / 107.7 | 53% / 43% | 2.63 / 2.96 | 65(17) / 54(22) |
| 2032 | 221.2 / 229.0 | 2 / 5 | 0 / 0 | 184.3 / 118.4 | 56% / 45% | 2.71 / 2.78 | 73(25) / 67(22) |
| 2033 | 208.2 / 227.8 | 0 / 4 | 0 / 0 | 231.7 / 112.9 | 62% / 43% | 2.56 / 2.91 | 74(34) / 63(21) |

Average AI club fund after each offseason ($M, avg / lowest club), before then after:

| Season | Before | After |
|---|---|---|
| 2026 | 49.4 / 14.7 | 50.8 / 15.9 |
| 2027 | 41.8 / 14.9 | 47.1 / 20.8 |
| 2028 | 42.2 / 9.2 | 45.1 / 13.1 |
| 2029 | 47.0 / 25.0 | 53.7 / 21.8 |
| 2030 | 50.5 / 12.1 | 53.7 / 11.5 |
| 2031 | 52.8 / 18.7 | 62.1 / 26.4 |
| 2032 | 60.0 / 14.2 | 49.0 / 13.9 |
| 2033 | 56.4 / 17.4 | 56.8 / 25.1 |

## What moved
- **Bonus spending roughly halved** (about 150 to 80-120 $M a year) and funds are healthier: the forecast keeps money for next year's re-signs, rebuilders carry fewer bonuses, and the lowest fund no longer sits at the bottom of the range as often. No club ended a season below $0 in either run.
- **Deals run longer** (avg years 2.7 to 2.9-3.1): contenders add a year on 70+ OVR players. Rebuilders still shorten veterans' deals but are outnumbered.
- **More clubs sit over the cap** (about 2-3 to 5-8 of 19) and payroll avg is about 10-20 $M higher in later years. Longer deals and fewer bonus-for-cap trades mean salary sits on the cap more. Tax-line hits are rare (2 club-seasons in 8 years), and one club lost a wanted re-sign in 2029. The apron still holds.
- **Star concentration eased**: the top-3 clubs hold 5 of the league's top-10 OVR players by 2032-2033 (was 6), and 8 clubs hold at least one (was 7).
- **Releases** (mostly roster cut-downs, not release-to-afford) are about 10% lower; core releases are similar.

## Worrying imbalance and tuning
- Over-cap clubs doubled. I did not tune this: they are all inside the apron (Bird rights), and the share trends down again by 2033 (4/19). If it should be lower, drop the contender +1 year (`FreeAgency.mode_years`) or cut `BALANCED_BONUS` lean for contenders.
- The contested-star price rise (3% a round up to 1.25x) hardly shows in these aggregates: stars mostly sign on day 1. Watch for it only in a league with fewer rich clubs.
- Not verified here: the trade lock against the wider trade/extension tests (only small focused tests were run, per instruction).
