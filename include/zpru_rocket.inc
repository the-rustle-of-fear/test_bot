/*
 * ZPRU boss rocket launcher API (zpru_rocket.inc) - v1.0.0
 * Provided by: zpru_boss_rocket.amxx (list it BEFORE a plugin that calls these natives).
 * Lets any plugin (for example one of the boss game modes) hand the launcher to a zombie.
 * Rule: this file stays backwards-compatible.
 */
#if defined _zpru_rocket_included
	#endinput
#endif
#define _zpru_rocket_included

#include <amxmodx>

#pragma reqlib zpru_boss_rocket
#if !defined AMXMODX_NOAUTOLOAD
	#pragma loadlib zpru_boss_rocket
#endif

/* Gives the launcher (right click with the knife). rockets = -1 uses start_rockets from the config. */
native zpru_rocket_give(id, rockets = -1);

/* Rockets the player holds now (0 if he has no launcher). */
native zpru_rocket_count(id);

/* Takes the launcher away. */
native zpru_rocket_clear(id);
