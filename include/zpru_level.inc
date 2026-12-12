/*
 * ZPRU level / rank API (zpru_level.inc) - v1.0.0
 * Provided by: zpru_level.amxx (list it BEFORE any plugin that uses these natives).
 * XP and level of a player, saved between maps and sessions. The rank TITLE of a level is a language key,
 * so every player reads it in his own language.
 * Rule: this file stays backwards-compatible.
 */
#if defined _zpru_level_included
	#endinput
#endif
#define _zpru_level_included

#include <amxmodx>

#pragma reqlib zpru_level
#if !defined AMXMODX_NOAUTOLOAD
	#pragma loadlib zpru_level
#endif

/* Total XP of a player (0 until his saved data has loaded). */
native zpru_level_get_xp(id);

/* His level, 0 = the first rank. */
native zpru_level_get_level(id);

/* The highest level there is. */
native zpru_level_get_max();

/* XP needed to REACH a level, or -1 if the level does not exist. */
native zpru_level_xp_for(level);

/* Adds (or, negative, removes) XP. The global xp_scale of the config is NOT applied here: the caller decides.
 * silent = true skips the level-up announcement. Returns the new total, or -1 if his data is not loaded. */
native zpru_level_add_xp(id, amount, bool:silent = false);

/* Sets the total XP exactly (admin tools); the level follows. No announcements. Returns the new total or -1. */
native zpru_level_set_xp(id, xp);

/* Fired when XP was added by the plugin's own rules or by zpru_level_add_xp. */
forward zpru_fw_xp_gain(id, amount, total);

/* Fired once for every level a player reaches. */
forward zpru_fw_level_up(id, level);

/* The rank title of a level in the language of player id ("Private", "Рядовой", ...). */
stock zpru_level_rank_name(id, level, out[], len)
{
	new key[40];
	formatex(key, charsmax(key), "ZPRU_LEVEL_RANK_%d", level);
	if (GetLangTransKey(key) != TransKey_Bad)
		formatex(out, len, "%L", id, key);
	else
		formatex(out, len, "%L", id, "ZPRU_LEVEL_RANK_GENERIC", level + 1);
}
