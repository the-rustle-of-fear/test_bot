/*
 * ZPRU bombardier class API (zpru_bombardier.inc) - v1.0.0
 * Provided by: zpru_class_bombardier.amxx (list it BEFORE any plugin that calls these natives).
 * Lets other plugins (gift boxes, admin menus) give the bombardier class or a special grenade.
 * Rule: this file stays backwards-compatible.
 */
#if defined _zpru_bombardier_included
	#endinput
#endif
#define _zpru_bombardier_included

#include <amxmodx>

#pragma reqlib zpru_class_bombardier
#if !defined AMXMODX_NOAUTOLOAD
	#pragma loadlib zpru_class_bombardier
#endif

/* Grenade effect types (must match the plugin's enum). */
enum ZpruGrenadeEffect
{
	ZPRU_GRENADE_NONE = -1,
	ZPRU_GRENADE_EXPLODE = 0,
	ZPRU_GRENADE_FIRE,
	ZPRU_GRENADE_FROST,
	ZPRU_GRENADE_FLARE,
	ZPRU_GRENADE_DISARM,
	ZPRU_GRENADE_PUSH,
	ZPRU_GRENADE_BLIND,
	ZPRU_GRENADE_SLOW,
	ZPRU_GRENADE_IMITATOR
}

/* Returns true if the player is currently a bombardier (has the class active). */
native bool:zpru_bombardier_get(id);

/* The zombie class ID registered for the bombardier (or -1 if not registered). */
native zpru_bombardier_class_id();

/*
 * Forces a player to become a bombardier right now.
 * Infects the player (if not already zombie) and sets the bombardier class.
 * Returns true on success.
 */
native bool:zpru_bombardier_give(id);

/*
 * Loads a special grenade effect into the player's next throw.
 * The player must be a bombardier. Returns true on success.
 */
native bool:zpru_bombardier_give_grenade(id, ZpruGrenadeEffect:effect);

/* Returns the grenade effect currently loaded for the player (ZPRU_GRENADE_NONE if empty). */
native ZpruGrenadeEffect:zpru_bombardier_pending(id);

/* Number of alive bombardiers right now. */
native zpru_bombardier_count();