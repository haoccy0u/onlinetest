# JOUST MVP Rule Assumptions (Standard Mode)

This project currently implements a playable local PvP MVP for Standard mode only.
The following assumptions were fixed to remove ambiguity:

1. Opening formation starts with 3 units each:
   - P1: Commander (1,1), Soldier (2,1), Soldier (1,2)
   - P2: Center-symmetric to P1 on 9x9 board: Commander (7,7), Soldier (6,7), Soldier (7,6)
2. Summon placement is allowed on any non-destroyed, non-block tile.
3. Replacement summon is allowed only on allied non-Commander units.
4. Unit action budget is exactly one action per turn:
   - Move OR Attack
5. Non-Archer movement/attack range equals reachable path distance up to MOV:
   - Pass through allied units
   - Cannot pass through enemy units, blocks, or destroyed tiles
6. Archer movement and attack are straight-line only and unlimited:
   - Can pass through allied units
   - Enemy units, blocks, and destroyed tiles stop the line
7. Archer ignores DEF when attacking units.
8. Killing a non-Commander enemy unit creates a block on that tile.
9. Any unit can attack a block; block HP is 1.
10. In Standard mode, attacker level-up (+1 HP, +1 ATK) triggers on killing a non-Commander unit.
11. Commander cannot level up.
12. Sleep:
   - Summoned on empty tile: sleeps (cannot act this turn), except Soldier
   - Summoned by replacement: acts immediately
13. Victory: defeat enemy Commander immediately ends the match.
