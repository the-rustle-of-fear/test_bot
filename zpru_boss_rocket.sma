/*
 * ZPRU Boss Rocket Launcher
 * Gives the Nemesis a rocket launcher on the knife's RIGHT CLICK: a slow-reloading, hard-hitting rocket.
 * It flies straight, leaves a glowing trail and explodes on impact. Humans in the blast take heavy damage
 * (fading with distance), are thrown back, see a red flash and a camera shake. The blast also damages
 * sandbag walls and sentry guns. A rocket is a glowing dot with a trail: no model, one stock sprite.
 * Other plugins can arm any zombie through zpru_rocket.inc (natives zpru_rocket_give / count / clear).
 * Config : configs/zpru_custom/boss_rocket.json
 * Lang   : data/lang/zpru_custom/zpru_boss_rocket.txt
 * Test   : zpru_test_boss_rocket  (status) | zpru_test_boss_rocket give   (arms you to try it)
 * Load order: after zpru_core, zp50_core and zp50_class_nemesis; before plugins that use zpru_rocket.inc.
 */
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <hamsandwich>
#include <zp50_core>
#include <zp50_class_nemesis>
#include <zpru_fx>
#include <zpru>
#include <zpru_rocket>

#define PLUGIN_ID	"boss_rocket"
#define TASK_STATUS	100
#define TASK_CHECK	200
#define TASK_FLIGHT	300

/* marks our rockets in an entity field the game does not use */
const ROCKET_MAGIC = 51515;

/* cosmetic timings only (not balance) */
const Float:FLIGHT_INTERVAL = 0.1;
const Float:STATUS_INTERVAL = 0.5;
const Float:CHECK_DELAY = 0.2;

/* ---- config (defaults are used when boss_rocket.json or a key is missing) ---- */
new bool:g_ForNemesis = true;
new g_StartRockets = 2, g_MaxRockets = 4, g_HealthBonus = 400, g_TintAlpha = 80;
new Float:g_RegenTime = 20.0, Float:g_LaunchRate = 2.0, Float:g_Speed = 1200.0, Float:g_Lifetime = 6.0;
new Float:g_Radius = 500.0, Float:g_MaxDamage = 300.0, Float:g_Knockback = 400.0, Float:g_PushForce = 60.0;
new bool:g_Shake = true, bool:g_Trail = true, bool:g_Dlight = true, bool:g_HurtStructures = true;
new g_FireSound[64];
new g_ExplodeSound[64] = "weapons/c4_explode1.wav";
new g_Color[3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new bool:g_CfgOk;

/* ---- state ---- */
new g_Sprite, g_MaxPlayers;
new g_Has, g_BonusGiven;
new g_Rockets[33];
new Float:g_NextLaunch[33], Float:g_NextRegen[33];
new Array:g_InFlight;

public plugin_natives()
{
	register_library("zpru_boss_rocket");
	register_native("zpru_rocket_give", "native_give");
	register_native("zpru_rocket_count", "native_count");
	register_native("zpru_rocket_clear", "native_clear");
}

public plugin_precache()
{
	register_plugin("ZPRU Boss Rocket", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);
	g_MaxPlayers = get_maxplayers();
	g_InFlight = ArrayCreate(1);
	zpru_ui_color(ZPRU_COLOR_WARNING, g_Color[0], g_Color[1], g_Color[2]);

	load_config();

	if (g_SpriteName[0] && file_exists(g_SpriteName))
		g_Sprite = precache_model(g_SpriteName);
	precache_optional(g_FireSound);
	precache_optional(g_ExplodeSound);
}

/* precaches a sound only when the file exists; otherwise the name is cleared */
precache_optional(sound[])
{
	if (!sound[0])
		return;
	new path[96];
	formatex(path, charsmax(path), "sound/%s", sound);
	if (file_exists(path))
		precache_sound(sound);
	else
		sound[0] = 0;
}

public plugin_init()
{
	RegisterHam(Ham_Weapon_SecondaryAttack, "weapon_knife", "fw_Secondary");
	RegisterHam(Ham_Touch, "info_target", "fw_RocketTouch");
	register_event("HLTV", "ev_new_round", "a", "1=0", "2=0");

	set_task(FLIGHT_INTERVAL, "task_flight", TASK_FLIGHT, _, _, "b");
	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_BOSS_ROCKET_LOG_NOCONF", "boss_rocket.json");
		return;
	}
	g_CfgOk = true;
	zpru_cfg_bool(j, "nemesis", g_ForNemesis);
	zpru_cfg_int(j, "start_rockets", g_StartRockets);
	zpru_cfg_int(j, "max_rockets", g_MaxRockets);
	zpru_cfg_float(j, "regen_time", g_RegenTime);
	zpru_cfg_float(j, "launch_rate", g_LaunchRate);
	zpru_cfg_float(j, "speed", g_Speed);
	zpru_cfg_float(j, "lifetime", g_Lifetime);
	zpru_cfg_float(j, "radius", g_Radius);
	zpru_cfg_float(j, "max_damage", g_MaxDamage);
	zpru_cfg_float(j, "knockback", g_Knockback);
	zpru_cfg_float(j, "push_force", g_PushForce);
	zpru_cfg_int(j, "health_bonus", g_HealthBonus);
	zpru_cfg_int(j, "tint_alpha", g_TintAlpha);
	zpru_cfg_bool(j, "shake", g_Shake);
	zpru_cfg_bool(j, "trail", g_Trail);
	zpru_cfg_bool(j, "dlight", g_Dlight);
	zpru_cfg_bool(j, "hurt_structures", g_HurtStructures);
	zpru_cfg_str(j, "fire_sound", g_FireSound, charsmax(g_FireSound));
	zpru_cfg_str(j, "explode_sound", g_ExplodeSound, charsmax(g_ExplodeSound));
	zpru_cfg_str(j, "sprite", g_SpriteName, charsmax(g_SpriteName));

	new cname[16];
	zpru_cfg_str(j, "color", cname, charsmax(cname));
	zpru_color_by_name(cname, g_Color[0], g_Color[1], g_Color[2]);
	json_free(j);

	g_MaxRockets = clamp(g_MaxRockets, 1, 20);
	g_StartRockets = clamp(g_StartRockets, 0, g_MaxRockets);
	if (g_RegenTime < 1.0)
		g_RegenTime = 1.0;
	g_LaunchRate = floatclamp(g_LaunchRate, 0.2, 30.0);
	g_Speed = floatclamp(g_Speed, 200.0, 4000.0);
	g_Lifetime = floatclamp(g_Lifetime, 1.0, 30.0);
	g_Radius = floatclamp(g_Radius, 50.0, 2000.0);
	if (g_MaxDamage < 1.0)
		g_MaxDamage = 1.0;
	g_Knockback = floatclamp(g_Knockback, 0.0, 3000.0);
	g_PushForce = floatclamp(g_PushForce, 0.0, 500.0);
	g_HealthBonus = max(g_HealthBonus, 0);
	g_TintAlpha = clamp(g_TintAlpha, 0, 255);
}

/* ------------------------------------------------------------------ natives */

public native_give(plugin, params)
{
	new id = get_param(1), rockets = get_param(2);
	if (id < 1 || id > g_MaxPlayers || !is_user_alive(id))
		return 0;
	give_launcher(id, rockets);
	return 1;
}

public native_count(plugin, params)
{
	new id = get_param(1);
	if (id < 1 || id > g_MaxPlayers || !(g_Has & (1 << (id & 31))))
		return 0;
	return g_Rockets[id];
}

public native_clear(plugin, params)
{
	new id = get_param(1);
	if (id >= 1 && id <= g_MaxPlayers)
		clear_launcher(id);
	return 1;
}

/* --------------------------------------------------------------- the owner */

/* a new Nemesis: the class plugin finishes its own setup in infect_post, so we look a moment later */
public zp_fw_core_infect_post(id, attacker)
{
	clear_launcher(id);
	if (g_ForNemesis)
		set_task(CHECK_DELAY, "task_check", id + TASK_CHECK);
}

public task_check(taskid)
{
	new id = taskid - TASK_CHECK;
	if (is_user_alive(id) && zp_core_is_zombie(id) && zp_class_nemesis_get(id))
		give_launcher(id, -1);
}

give_launcher(id, rockets)
{
	g_Has |= (1 << (id & 31));
	g_Rockets[id] = (rockets < 0) ? g_StartRockets : clamp(rockets, 0, g_MaxRockets);
	g_NextLaunch[id] = 0.0;
	g_NextRegen[id] = get_gametime() + g_RegenTime;

	/* the launcher makes the boss sturdier, once */
	if (g_HealthBonus > 0 && !(g_BonusGiven & (1 << (id & 31))))
	{
		g_BonusGiven |= (1 << (id & 31));
		set_user_health_bonus(id, g_HealthBonus);
	}

	remove_task(id + TASK_STATUS);
	set_task(STATUS_INTERVAL, "task_status", id + TASK_STATUS, _, _, "b");
	zpru_hud_set(ZPRU_ZONE_LOW_CENTRE, ZPRU_COLOR_ZOMBIE, 4.0);
	show_hudmessage(id, "%L", id, "ZPRU_BOSS_ROCKET_H_READY");
}

set_user_health_bonus(id, bonus)
{
	new Float:hp;
	pev(id, pev_health, hp);
	set_pev(id, pev_health, hp + float(bonus));
}

clear_launcher(id)
{
	remove_task(id + TASK_STATUS);
	remove_task(id + TASK_CHECK);
	g_Has &= ~(1 << (id & 31));
	g_BonusGiven &= ~(1 << (id & 31));
	g_Rockets[id] = 0;
}

/* rockets come back one at a time; the status line shows rockets and the reload countdown */
public task_status(taskid)
{
	new id = taskid - TASK_STATUS;
	if (!is_user_alive(id) || !(g_Has & (1 << (id & 31))))
	{
		remove_task(taskid);
		return;
	}

	new Float:now = get_gametime();
	if (g_Rockets[id] < g_MaxRockets && now >= g_NextRegen[id])
	{
		g_Rockets[id]++;
		g_NextRegen[id] = now + g_RegenTime;
	}

	zpru_hud_set(ZPRU_ZONE_RIGHT_MIDDLE, ZPRU_COLOR_ZOMBIE, 0.6);
	new Float:wait = g_NextLaunch[id] - now;
	if (g_Rockets[id] < 1)
		show_hudmessage(id, "%L", id, "ZPRU_BOSS_ROCKET_STATUS_EMPTY", g_Rockets[id], g_MaxRockets, floatround(g_NextRegen[id] - now, floatround_ceil));
	else if (wait > 0.0)
		show_hudmessage(id, "%L", id, "ZPRU_BOSS_ROCKET_STATUS_WAIT", g_Rockets[id], g_MaxRockets, floatround(wait, floatround_ceil));
	else
		show_hudmessage(id, "%L", id, "ZPRU_BOSS_ROCKET_STATUS_READY", g_Rockets[id], g_MaxRockets);
}

/* ------------------------------------------------------------------ launching */

/* the knife's right click: with a rocket in the launcher it fires instead of stabbing */
public fw_Secondary(weapon)
{
	new id = pev(weapon, pev_owner);
	if (id < 1 || id > g_MaxPlayers || !(g_Has & (1 << (id & 31))) || !is_user_alive(id))
		return HAM_IGNORED;
	if (g_Rockets[id] < 1)
		return HAM_IGNORED;

	launch(id);
	return HAM_SUPERCEDE;
}

launch(id)
{
	new Float:now = get_gametime();
	if (now < g_NextLaunch[id])
		return;
	g_NextLaunch[id] = now + g_LaunchRate;
	g_Rockets[id]--;
	if (g_Rockets[id] + 1 >= g_MaxRockets)
		g_NextRegen[id] = now + g_RegenTime;

	new Float:origin[3], Float:ofs[3], Float:ang[3], Float:fwd[3], Float:start[3], Float:vel[3], i;
	pev(id, pev_origin, origin);
	pev(id, pev_view_ofs, ofs);
	pev(id, pev_v_angle, ang);
	angle_vector(ang, ANGLEVECTOR_FORWARD, fwd);
	for (i = 0; i < 3; i++)
	{
		start[i] = origin[i] + ofs[i] + fwd[i] * 40.0;
		vel[i] = fwd[i] * g_Speed;
	}

	if (!create_rocket(id, start, vel))
		return;

	/* a little kick back, a muzzle flash and the launch sound */
	if (g_PushForce > 0.0)
	{
		new Float:v[3];
		pev(id, pev_velocity, v);
		for (i = 0; i < 3; i++)
			v[i] -= fwd[i] * g_PushForce;
		set_pev(id, pev_velocity, v);
	}
	new istart[3];
	FVecIVec(start, istart);
	zpru_fx_flash(istart, g_Color[0], g_Color[1], g_Color[2], 30, 6, 25);
	if (g_FireSound[0])
		engfunc(EngFunc_EmitAmbientSound, 0, start, g_FireSound, 1.0, ATTN_NORM, 0, PITCH_NORM);
}

create_rocket(owner, const Float:start[3], const Float:vel[3])
{
	new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"));
	if (!pev_valid(ent))
		return 0;

	new Float:mins[3] = { -4.0, -4.0, -4.0 }, Float:maxs[3] = { 4.0, 4.0, 4.0 }, Float:color[3];
	color[0] = float(g_Color[0]);
	color[1] = float(g_Color[1]);
	color[2] = float(g_Color[2]);

	set_pev(ent, pev_classname, "zpru_rocket");
	if (g_SpriteName[0] && g_Sprite)
		engfunc(EngFunc_SetModel, ent, g_SpriteName);
	set_pev(ent, pev_movetype, MOVETYPE_FLY);
	set_pev(ent, pev_solid, SOLID_BBOX);
	set_pev(ent, pev_owner, owner);
	set_pev(ent, pev_iuser4, ROCKET_MAGIC);
	set_pev(ent, pev_fuser1, get_gametime() + g_Lifetime);
	set_pev(ent, pev_rendermode, kRenderGlow);
	set_pev(ent, pev_renderfx, kRenderFxNoDissipation);
	set_pev(ent, pev_rendercolor, color);
	set_pev(ent, pev_renderamt, 255.0);
	set_pev(ent, pev_scale, 0.9);
	engfunc(EngFunc_SetSize, ent, mins, maxs);
	engfunc(EngFunc_SetOrigin, ent, start);
	set_pev(ent, pev_velocity, vel);

	if (g_Trail)
		zpru_fx_trail(ent, g_Sprite, g_Color[0], g_Color[1], g_Color[2], 10, 12, 220);
	ArrayPushCell(g_InFlight, ent);
	return ent;
}

bool:is_rocket(ent)
{
	return (pev_valid(ent) && pev(ent, pev_iuser4) == ROCKET_MAGIC);
}

/* ------------------------------------------------------------------- flight */

/* ten times a second: a light on every rocket, and rockets that flew too long explode */
public task_flight()
{
	new n = ArraySize(g_InFlight);
	if (!n)
		return;

	new i, ent, Float:now = get_gametime(), Float:expiry, Float:o[3], io[3];
	for (i = n - 1; i >= 0; i--)
	{
		ent = ArrayGetCell(g_InFlight, i);
		if (!is_rocket(ent))
		{
			ArrayDeleteItem(g_InFlight, i);
			continue;
		}
		pev(ent, pev_fuser1, expiry);
		if (now >= expiry)
		{
			explode(ent);
			continue;
		}
		if (g_Dlight)
		{
			pev(ent, pev_origin, o);
			FVecIVec(o, io);
			zpru_fx_aura(io, g_Color[0], g_Color[1], g_Color[2], 14, 2);
		}
	}
}

/* a rocket explodes on whatever it hits, except the one who fired it */
public fw_RocketTouch(ent, other)
{
	if (!is_rocket(ent))
		return HAM_IGNORED;
	if (other == pev(ent, pev_owner))
		return HAM_IGNORED;
	explode(ent);
	return HAM_SUPERCEDE;
}

/* ------------------------------------------------------------------- blast */

explode(ent)
{
	new Float:origin[3], iorigin[3], owner = pev(ent, pev_owner);
	pev(ent, pev_origin, origin);
	FVecIVec(origin, iorigin);

	/* look and sound: two rings, a big flash, sparks */
	zpru_fx_ring(iorigin, g_Sprite, g_Color[0], g_Color[1], g_Color[2], floatround(g_Radius), 9, 28, 210);
	zpru_fx_ring(iorigin, g_Sprite, g_Color[0], g_Color[1], g_Color[2], floatround(g_Radius * 0.55), 6, 18, 210);
	zpru_fx_flash(iorigin, g_Color[0], g_Color[1], g_Color[2], 90, 14, 12);
	zpru_fx_sparks(iorigin);
	if (g_ExplodeSound[0])
		engfunc(EngFunc_EmitAmbientSound, 0, origin, g_ExplodeSound, 1.0, ATTN_NORM, 0, PITCH_NORM);

	new attacker = (owner >= 1 && owner <= g_MaxPlayers && is_user_connected(owner)) ? owner : 0;
	hurt_humans(ent, origin, attacker);
	if (g_HurtStructures)
		hurt_structures(ent, origin, attacker);

	/* out of the flight list and out of the world */
	new i;
	for (i = 0; i < ArraySize(g_InFlight); i++)
	{
		if (ArrayGetCell(g_InFlight, i) == ent)
		{
			ArrayDeleteItem(g_InFlight, i);
			break;
		}
	}
	engfunc(EngFunc_RemoveEntity, ent);
}

/* humans in the radius with a clear line: damage and push fall off with distance; flash and shake */
hurt_humans(ent, const Float:origin[3], attacker)
{
	new id, Float:vo[3], Float:dist, Float:frac, Float:power, Float:vel[3], Float:dir[3], Float:len, i;
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_alive(id) || zp_core_is_zombie(id) || id == attacker)
			continue;
		pev(id, pev_origin, vo);
		dist = get_distance_f(origin, vo);
		if (dist > g_Radius)
			continue;

		engfunc(EngFunc_TraceLine, origin, vo, IGNORE_MONSTERS, ent, 0);
		get_tr2(0, TR_flFraction, frac);
		if (frac < 1.0)
			continue;

		power = 1.0 - dist / g_Radius;
		if (g_TintAlpha > 0)
			zpru_screen_flash(id, g_Color[0], g_Color[1], g_Color[2], floatround(float(g_TintAlpha) * (0.4 + 0.6 * power)), 0.7, 0.2);
		if (g_Shake)
			zpru_fx_shake(id, 4.0 + 10.0 * power, 1.2, 3.0);

		ExecuteHamB(Ham_TakeDamage, id, ent, attacker, g_MaxDamage * power, DMG_BLAST);

		if (g_Knockback > 0.0 && is_user_alive(id))
		{
			for (i = 0; i < 3; i++)
				dir[i] = vo[i] - origin[i];
			len = floatsqroot(dir[0] * dir[0] + dir[1] * dir[1] + dir[2] * dir[2]);
			if (len > 1.0)
			{
				pev(id, pev_velocity, vel);
				for (i = 0; i < 3; i++)
					vel[i] += dir[i] / len * g_Knockback * power;
				vel[2] += 160.0 * power;
				set_pev(id, pev_velocity, vel);
			}
		}
	}
}

/* sandbag walls and sentry guns inside the radius take the same damage (found by their class names) */
hurt_structures(ent, const Float:origin[3], attacker)
{
	new target, cls[24], Float:to[3], Float:dist, Float:power;
	while ((target = engfunc(EngFunc_FindEntityInSphere, target, origin, g_Radius)) != 0)
	{
		if (!pev_valid(target) || target == ent)
			continue;
		pev(target, pev_classname, cls, charsmax(cls));
		if (!equal(cls, "zpru_sandbag") && !equal(cls, "zpru_sentry"))
			continue;
		pev(target, pev_origin, to);
		dist = get_distance_f(origin, to);
		power = 1.0 - dist / g_Radius;
		if (power > 0.0)
			ExecuteHamB(Ham_TakeDamage, target, ent, attacker, g_MaxDamage * power, DMG_BLAST);
	}
}

/* ------------------------------------------------------------------ cleanup */

public ev_new_round()
{
	new i;
	for (i = ArraySize(g_InFlight) - 1; i >= 0; i--)
	{
		new ent = ArrayGetCell(g_InFlight, i);
		if (pev_valid(ent))
			engfunc(EngFunc_RemoveEntity, ent);
	}
	ArrayClear(g_InFlight);
	for (i = 1; i <= g_MaxPlayers; i++)
		clear_launcher(i);
}

public zp_fw_core_cure_post(id, attacker)
{
	clear_launcher(id);
}

public client_disconnected(id)
{
	clear_launcher(id);
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_BOSS_ROCKET_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_BOSS_ROCKET_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new arg[8];
	read_argv(1, arg, charsmax(arg));

	/* arms the admin with the launcher, whatever his team, to see the rocket and the blast */
	if (equali(arg, "give") && id >= 1 && id <= g_MaxPlayers && is_user_alive(id))
	{
		give_launcher(id, -1);
		return PLUGIN_HANDLED;
	}

	new yn[24], i, holders;
	for (i = 1; i <= g_MaxPlayers; i++)
	{
		if (g_Has & (1 << (i & 31)))
			holders++;
	}

	console_print(id, "%L", id, "ZPRU_BOSS_ROCKET_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_BOSS_ROCKET_T_JSON", yn);
	yesno(id, g_ForNemesis, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_BOSS_ROCKET_T_WHO", yn, g_HealthBonus);
	console_print(id, "%L", id, "ZPRU_BOSS_ROCKET_T_ROCKETS", g_StartRockets, g_MaxRockets, g_RegenTime, g_LaunchRate);
	console_print(id, "%L", id, "ZPRU_BOSS_ROCKET_T_BLAST", g_Speed, g_Radius, g_MaxDamage, g_Knockback);
	yesno(id, bool:(g_Sprite != 0), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_BOSS_ROCKET_T_FX", g_SpriteName, yn);
	console_print(id, "%L", id, "ZPRU_BOSS_ROCKET_T_NOW", holders, ArraySize(g_InFlight));
	console_print(id, "%L", id, "ZPRU_BOSS_ROCKET_T_HELP");
	return PLUGIN_HANDLED;
}
