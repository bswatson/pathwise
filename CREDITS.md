# Credits

Quest Log Router is free software, released under the GNU General Public License v3.0 (see `LICENSE`).

It builds on data and formulas from these GPL-licensed projects:

- **Questie** and **QuestieDB** (GPL-3.0): the quest, NPC, object and item database Quest Log Router plans
  from, drop rates, and the WoW Forever quest XP formula that `Data/QuestieSource.lua` mirrors
  (`Source.QuestXPAt`).
- **Shortest Path Forever** (GPL-3.0): travel times and guidance through its public API, and the
  zeppelin and boat dock coordinates in `Data/Transit.lua`, taken from its transport data.

Other addons Quest Log Router reads through their public APIs or saved data, when installed: Attune,
ForeverDungeonJournal, Auctionator, Syndicator, Pawn, GearQuest Forever and TomTom.
