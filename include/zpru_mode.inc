/*
 * ZPRU game-mode helpers (zpru_mode.inc) - v1.0.0
 * Shared by every zpru_mode_* plugin. Needs zpru.inc (zpru_core). Stocks only: unused ones cost nothing.
 */
#if defined _zpru_mode_included
	#endinput
#endif
#define _zpru_mode_included

#include <amxmodx>
#include <fakemeta>
#include <zpru>
#include <zpru_fx>

/* choose_pre helper: PLUGIN_HANDLED = "not this round". chance 0 = never at random (admin/vote only). */
stock zpru_mode_roll(chance, min_players, skipchecks)
{
	if (skipchecks)
		return PLUGIN_CONTINUE;
	if (chance < 1 || random_num(1, chance) != 1)
		return PLUGIN_HANDLED;
	if (zpru_alive_count() < min_players)
		return PLUGIN_HANDLED;
	return PLUGIN_CONTINUE;
}

/* Precaches the sounds of a string Array and removes entries whose file does not exist. */
stock zpru_mode_precache_sounds(Array:list)
{
	new i, name[96], path[110];
	for (i = ArraySize(list) - 1; i >= 0; i--)
	{
		ArrayGetString(list, i, name, charsmax(name));
		formatex(path, charsmax(path), "sound/%s", name);
		if (file_exists(path))
			precache_sound(name);
		else
			ArrayDeleteItem(list, i);
	}
}

/* Precaches player models given as names ("leet" -> models/player/leet/leet.mdl); drops missing ones. */
stock zpru_mode_precache_models(Array:list)
{
	new i, name[64], path[140];
	for (i = ArraySize(list) - 1; i >= 0; i--)
	{
		ArrayGetString(list, i, name, charsmax(name));
		formatex(path, charsmax(path), "models/player/%s/%s.mdl", name, name);
		if (file_exists(path))
			precache_model(path);
		else
			ArrayDeleteItem(list, i);
	}
}

/* Plays a random sound of the list to everybody. */
stock zpru_mode_play_sound(Array:list)
{
	new n = ArraySize(list);
	if (n < 1)
		return;
	new snd[96];
	ArrayGetString(list, random_num(0, n - 1), snd, charsmax(snd));
	client_cmd(0, "spk ^"%s^"", snd);
}

/* Round-start announcement in the top-centre HUD zone. lang_key gets one %s (a player name). */
stock zpru_mode_notice(const lang_key[], const name[], ZpruColor:color)
{
	zpru_hud_set(ZPRU_ZONE_TOP_CENTRE, color, 5.0, 1);
	show_hudmessage(0, "%L", LANG_PLAYER, lang_key, name);
}

/*
 * Map lighting for a mode. Uses ZP's own cvar zp_lighting when it exists (the old value is returned in prev)
 * and also applies the light style at once. lights = "a" (darkest) .. "z" (brightest); "" = do nothing.
 */
stock zpru_mode_lighting_set(const lights[], prev[], len)
{
	prev[0] = 0;
	if (!lights[0])
		return;
	if (cvar_exists("zp_lighting"))
	{
		get_cvar_string("zp_lighting", prev, len);
		set_cvar_string("zp_lighting", lights);
	}
	engfunc(EngFunc_LightStyle, 0, lights);
}

/* Gives zp_lighting its old value back (ZP re-applies it at the next round). */
stock zpru_mode_lighting_restore(const prev[])
{
	if (!cvar_exists("zp_lighting"))
		return;
	set_cvar_string("zp_lighting", prev);
	if (prev[0] && !equal(prev, "0"))
		engfunc(EngFunc_LightStyle, 0, prev);
}
