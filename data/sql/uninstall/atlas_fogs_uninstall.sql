-- mod-atlas: removes the fog rows of atlas_fogs.sql (tools/clones/gen_sql.py; reserved IDs only).
-- Not applied automatically. Run it by hand against acore_world, then restart. While
-- data/sql/db-world/base/atlas_fogs.sql is in the module, the next update installs the rows again: move
-- it back to data/sql/staged/ first to keep them out.

DELETE FROM `spell_dbc` WHERE `ID` BETWEEN 90400 AND 90449 AND `Name_Lang_enUS` IN ('Timeways Mist', 'Wildwood Mist', 'Dragonsmoke', 'Fel Haze', 'Stormhaze', 'Giantsbreath', 'Battle Smoke', 'Forge Smog', 'Shattered Mist', 'Rime of the Scourge', 'Plague Ash', 'Plague Pall', 'The Overrun', 'Blizzard-swept', 'Plague-cloud');
DROP TABLE IF EXISTS `atlas_fog`;
DELETE FROM `updates` WHERE `name` = 'atlas_fogs.sql';
