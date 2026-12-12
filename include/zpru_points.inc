/*
 * ZPRU shared map points (zpru_points.inc) - v1.0.0
 * Provided by: zpru_points.amxx (list it after zpru_core and BEFORE the plugins that use it).
 * A point belongs to a "kind" (a short name such as "altar" or "giftbox") and is stored per map in
 * configs/zpru_custom/points/<map>.json. A point is a GROUND position (the player's feet): add your own
 * height offset when you place something on it. Without any saved point of a kind, zpru_points_random()
 * can fall back to the map's player spawns (also converted to ground position).
 * Rule: this file stays backwards-compatible.
 */
#if defined _zpru_points_included
	#endinput
#endif
#define _zpru_points_included

#include <amxmodx>

#pragma reqlib zpru_points
#if !defined AMXMODX_NOAUTOLOAD
	#pragma loadlib zpru_points
#endif

/* Number of saved points of a kind. */
native zpru_points_count(const kind[]);

/* Point number "index" (0-based) of a kind. Returns false if it does not exist. */
native bool:zpru_points_get(const kind[], index, Float:origin[3]);

/* A random point of the kind; with fallback_to_spawns and no saved point, a random map spawn. */
native bool:zpru_points_random(const kind[], Float:origin[3], bool:fallback_to_spawns = true);

/* Saves a new point (written to the map file at once). Returns the new count of the kind, or -1. */
native zpru_points_add(const kind[], const Float:origin[3]);

/* Deletes point number "index" of the kind. Returns true on success. */
native bool:zpru_points_remove(const kind[], index);

/* Fired after the points of a kind changed (added or deleted); use it to refresh what you placed. */
forward zpru_fw_points_changed(const kind[]);
