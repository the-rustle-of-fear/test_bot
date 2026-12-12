/*
 * ZPRU Game Mode: Spy
 * One random human becomes the Spy: nearly invisible, armed with an M3 shotgun that hits much harder than
 * normal, and able to blink a short way (right click). He shows up for a moment when he is hit or fires.
 * Everyone else is a zombie.
 * Effects are drawn by code and reuse ONE stock sprite (sprites/ledglow.spr): no custom files.
 * Config : configs/zpru_custom/mode_spy.json
 * Lang   : data/lang/zpru_custom/zpru_mode_spy.txt
 * Test   : zpru_test_mode_spy  (status) | zpru_test_mode_spy start
 * Load order: after zpru_core and zp50_gamemodes, ABOVE zp50_ambience_sounds.
 */
#include <amxmodx>
#include <amxmisc>
#include <fun>
#include <cstrike>
#include <fakemeta>
#include <hamsandwich>
#include <cs_ham_bots_api>
#include <cs_maxspeed_api>
#include <cs_player_models_api>
#include <zp50_core>
#include <zp50_gamemodes>
#include <zp50_deathmatch>
#include <zpru_mode>
#include <zpru_move>

#define PLUGIN_ID	"mode_spy"
#define TASK_APPLY	2000
#define TASK_HIDE	2100
#define TASK_READY	2200

#define flag_get(%1,%2)		(%1 & (1 << (%2 & 31)))
#define flag_set(%1,%2)		%1 |= (1 << (%2 & 31))
#define flag_unset(%1,%2)	%1 &= ~(1 << (%2 & 31))

/* cosmetic timing only (not balance) */
const Float:APPLY_DELAY = 0.1;

/* ---- config (defaults are used when mode_spy.json or a key is missing) ---- */
new g_ZpName[32] = "Spy Mode";
new g_Chance = 20, g_MinPlayers = 0;
new bool:g_AllowRespawn = false, bool:g_ShowHud = true, bool:g_PlaySounds = true;
new g_Health = 0, g_HealthPerPlayer = 60;
new Float:g_Speed = 1.0, Float:g_Gravity = 1.0, Float:g_DamageMult = 2.0;
new g_WeaponName[24] = "weapon_m3";
new g_WeaponId = CSW_M3, g_BpAmmo = 32;
new bool:g_WeaponLock = true;
new g_InvisAlpha = 15;
new Float:g_RevealTime = 1.3;
new bool:g_RevealOnFire = true;
new g_BlinkLimit = 2, g_BlinkRange = 700;
new Float:g_BlinkCooldown = 12.0;
new g_BlinkSound[64] = "ambience/chimes.wav";
new g_FlashAlpha = 60;
new g_FxColor[3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new bool:g_CfgOk;
new Array:g_Models, Array:g_Sounds;

/* ---- state ---- */
new g_ModeId = ZP_INVALID_GAME_MODE;
new g_Sprite;
new g_Target;
new g_IsSpy;
new g_MaxPlayers;
new g_ClipBefore[33], g_BlinkUsed[33];
new Float:g_NextBlink[33];
new bool:g_PrevAllowInfect = true;

public plugin_precache()
{
	register_plugin("ZPRU Mode: Spy", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);

	g_MaxPlayers = get_maxplayers();
	g_Models = ArrayCreate(32);
	g_Sounds = ArrayCreate(64);
	zpru_ui_color(ZPRU_COLOR_NEUTRAL, g_FxColor[0], g_FxColor[1], g_FxColor[2]);

	load_config();

	if (g_SpriteName[0] && file_exists(g_SpriteName))
		g_Sprite = precache_model(g_SpriteName);
	if (g_BlinkSound[0])
	{
		new path[80];
		formatex(path, charsmax(path), "sound/%s", g_BlinkSound);
		if (file_exists(path))
			precache_sound(g_BlinkSound);
		else
			g_BlinkSound[0] = 0;
	}
	zpru_mode_precache_models(g_Models);
	zpru_mode_precache_sounds(g_Sounds);

	/* the mode must be registered at precache (and listed above zp50_ambience_sounds) */
	g_ModeId = zp_gamemodes_register(g_ZpName);
}

public plugin_init()
{
	RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage");
	RegisterHamBots(Ham_TakeDamage, "fw_TakeDamage");
	RegisterHam(Ham_Killed, "player", "fw_Killed_Post", 1);
	RegisterHamBots(Ham_Killed, "fw_Killed_Post", 1);
	RegisterHam(Ham_Weapon_PrimaryAttack, g_WeaponName, "fw_Primary_Pre");
	RegisterHam(Ham_Weapon_PrimaryAttack, g_WeaponName, "fw_Primary_Post", 1);
	RegisterHam(Ham_Touch, "weaponbox", "fw_TouchWeapon");
	RegisterHam(Ham_Touch, "armoury_entity", "fw_TouchWeapon");
	RegisterHam(Ham_Touch, "weapon_shield", "fw_TouchWeapon");
	register_forward(FM_PlayerPreThink, "fw_PreThink");
	register_clcmd("drop", "clcmd_drop");

	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

/* ------------------------------------------------------------------ config */

load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_MODE_SPY_LOG_NOCONF", "mode_spy.json");
		ArrayPushString(g_Models, "leet");
		ArrayPushString(g_Models, "sas");
		return;
	}
	g_CfgOk = true;

	zpru_cfg_str(j, "zp_name", g_ZpName, charsmax(g_ZpName));
	zpru_cfg_int(j, "chance", g_Chance);
	zpru_cfg_int(j, "min_players", g_MinPlayers);
	zpru_cfg_bool(j, "allow_respawn", g_AllowRespawn);
	zpru_cfg_bool(j, "show_hud", g_ShowHud);
	zpru_cfg_bool(j, "sounds", g_PlaySounds);
	zpru_cfg_list(j, "start_sounds", g_Sounds);

	zpru_cfg_int(j, "spy.health", g_Health);
	zpru_cfg_int(j, "spy.health_per_player", g_HealthPerPlayer);
	zpru_cfg_float(j, "spy.speed", g_Speed);
	zpru_cfg_float(j, "spy.gravity", g_Gravity);
	zpru_cfg_float(j, "spy.damage_mult", g_DamageMult);
	zpru_cfg_str(j, "spy.weapon", g_WeaponName, charsmax(g_WeaponName));
	zpru_cfg_int(j, "spy.bp_ammo", g_BpAmmo);
	zpru_cfg_bool(j, "spy.weapon_lock", g_WeaponLock);
	zpru_cfg_int(j, "spy.invisibility_alpha", g_InvisAlpha);
	zpru_cfg_float(j, "spy.reveal_time", g_RevealTime);
	zpru_cfg_bool(j, "spy.reveal_on_fire", g_RevealOnFire);
	zpru_cfg_int(j, "spy.blink_limit", g_BlinkLimit);
	zpru_cfg_float(j, "spy.blink_cooldown", g_BlinkCooldown);
	zpru_cfg_int(j, "spy.blink_range", g_BlinkRange);
	zpru_cfg_str(j, "spy.blink_sound", g_BlinkSound, charsmax(g_BlinkSound));
	zpru_cfg_list(j, "spy.models", g_Models);

	zpru_cfg_int(j, "fx.start_flash_alpha", g_FlashAlpha);
	zpru_cfg_str(j, "fx.sprite", g_SpriteName, charsmax(g_SpriteName));

	new cname[16];
	zpru_cfg_str(j, "fx.color", cname, charsmax(cname));
	zpru_color_by_name(cname, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
	json_free(j);

	g_InvisAlpha = clamp(g_InvisAlpha, 0, 255);
	g_FlashAlpha = clamp(g_FlashAlpha, 0, 255);
	g_BpAmmo = clamp(g_BpAmmo, 0, 250);
	g_BlinkLimit = max(g_BlinkLimit, 0);
	g_BlinkRange = clamp(g_BlinkRange, 128, 8000);
	if (g_Speed <= 0.0)
		g_Speed = 1.0;
	g_WeaponId = get_weaponid(g_WeaponName);
	if (!g_WeaponId)
	{
		copy(g_WeaponName, charsmax(g_WeaponName), "weapon_m3");
		g_WeaponId = CSW_M3;
	}
	if (!ArraySize(g_Models))
	{
		ArrayPushString(g_Models, "leet");
		ArrayPushString(g_Models, "sas");
	}
}

/* -------------------------------------------------------------- ZP forwards */

public zp_fw_deathmatch_respawn_pre(id)
{
	if (zp_gamemodes_get_current() != g_ModeId)
		return PLUGIN_CONTINUE;
	return g_AllowRespawn ? PLUGIN_CONTINUE : PLUGIN_HANDLED;
}

public zp_fw_core_spawn_post(id)
{
	if (flag_get(g_IsSpy, id))
		clear_spy(id);

	/* during this mode a respawned player always comes back as a zombie */
	if (zp_gamemodes_get_current() == g_ModeId)
		zp_core_respawn_as_zombie(id, true);
}

public zp_fw_gamemodes_choose_pre(game_mode_id, skipchecks)
{
	if (game_mode_id != g_ModeId)
		return PLUGIN_CONTINUE;
	return zpru_mode_roll(g_Chance, g_MinPlayers, skipchecks);
}

public zp_fw_gamemodes_choose_post(game_mode_id, target_player)
{
	if (game_mode_id != g_ModeId)
		return;
	g_Target = (target_player == RANDOM_TARGET_PLAYER) ? zpru_random_alive() : target_player;
}

public zp_fw_gamemodes_start(game_mode_id)
{
	if (game_mode_id != g_ModeId || !is_user_alive(g_Target))
		return;

	/* zombies hurt the spy instead of infecting him; the old value is restored when the mode ends */
	g_PrevAllowInfect = bool:zp_gamemodes_get_allow_infect();
	zp_gamemodes_set_allow_infect(false);

	/* force_cure fires zp_fw_core_cure_post, where the spy kit is applied */
	flag_set(g_IsSpy, g_Target);
	zp_core_force_cure(g_Target);
	set_task(APPLY_DELAY, "task_apply", g_Target + TASK_APPLY);

	new id;
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_alive(id) || flag_get(g_IsSpy, id) || zp_core_is_zombie(id))
			continue;
		zp_core_infect(id);
	}

	start_effects();
}

public zp_fw_gamemodes_end(game_mode_id)
{
	if (game_mode_id != g_ModeId)
		return;
	zp_gamemodes_set_allow_infect(g_PrevAllowInfect);
	new id;
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (flag_get(g_IsSpy, id))
			clear_spy(id);
	}
}

public zp_fw_core_cure_post(id, attacker)
{
	if (flag_get(g_IsSpy, id))
		apply_spy(id);
}

public zp_fw_core_infect(id, attacker)
{
	if (flag_get(g_IsSpy, id))
		clear_spy(id);
}

public client_disconnected(id)
{
	if (flag_get(g_IsSpy, id))
		clear_spy(id);
}

/* ---------------------------------------------------------------- spy kit */

public task_apply(taskid)
{
	/* second pass: another plugin loaded later may have changed health/model after force_cure */
	apply_spy(taskid - TASK_APPLY);
}

apply_spy(id)
{
	if (!is_user_alive(id) || !flag_get(g_IsSpy, id))
		return;

	new hp = (g_Health > 0) ? g_Health : g_HealthPerPlayer * zpru_alive_count();
	set_user_health(id, hp);
	set_user_gravity(id, g_Gravity);
	cs_set_player_maxspeed(id, g_Speed, true);

	new model[32];
	ArrayGetString(g_Models, random_num(0, ArraySize(g_Models) - 1), model, charsmax(model));
	cs_set_player_model(id, model);

	strip_user_weapons(id);
	give_item(id, "weapon_knife");
	give_item(id, g_WeaponName);
	cs_set_user_bpammo(id, g_WeaponId, g_BpAmmo);
	engclient_cmd(id, g_WeaponName);

	g_BlinkUsed[id] = 0;
	g_NextBlink[id] = 0.0;
	hide_spy(id);
	show_hint(id, "ZPRU_MODE_SPY_H_READY", g_BlinkLimit);
}

clear_spy(id)
{
	remove_task(id + TASK_APPLY);
	remove_task(id + TASK_HIDE);
	remove_task(id + TASK_READY);
	if (is_user_connected(id))
		set_user_rendering(id);
	g_BlinkUsed[id] = 0;
	flag_unset(g_IsSpy, id);
}

/* nearly invisible: dark shell + low alpha. alpha 0 in the config = no stealth at all */
hide_spy(id)
{
	if (g_InvisAlpha > 0)
		set_user_rendering(id, kRenderFxGlowShell, 20, 20, 20, kRenderTransAlpha, g_InvisAlpha);
}

reveal_spy(id)
{
	if (g_InvisAlpha < 1)
		return;
	set_user_rendering(id, kRenderFxGlowShell, g_FxColor[0], g_FxColor[1], g_FxColor[2], kRenderNormal, zpru_ui_glow_max());
	remove_task(id + TASK_HIDE);
	set_task(g_RevealTime, "task_hide", id + TASK_HIDE);
}

public task_hide(taskid)
{
	new id = taskid - TASK_HIDE;
	if (is_user_alive(id) && flag_get(g_IsSpy, id))
		hide_spy(id);
}

public clcmd_drop(id)
{
	if (g_WeaponLock && flag_get(g_IsSpy, id))
		return PLUGIN_HANDLED;
	return PLUGIN_CONTINUE;
}

public fw_TouchWeapon(weapon, id)
{
	if (g_WeaponLock && id >= 1 && id <= g_MaxPlayers && flag_get(g_IsSpy, id) && is_user_alive(id))
		return HAM_SUPERCEDE;
	return HAM_IGNORED;
}

/* ------------------------------------------------------------------ blink */

/* right click = blink (the shotgun has no use for it) */
public fw_PreThink(id)
{
	if (!flag_get(g_IsSpy, id) || !is_user_alive(id))
		return FMRES_IGNORED;

	new buttons = pev(id, pev_button);
	if ((buttons & IN_ATTACK2) && !(pev(id, pev_oldbuttons) & IN_ATTACK2))
		try_blink(id);
	return FMRES_IGNORED;
}

try_blink(id)
{
	new Float:now = get_gametime();
	if (now < g_NextBlink[id])
		return;
	if (g_BlinkUsed[id] >= g_BlinkLimit)
	{
		g_NextBlink[id] = now + 2.0;
		show_hint(id, "ZPRU_MODE_SPY_H_EMPTY", 0);
		return;
	}

	new Float:dest[3];
	if (!zpru_move_find_blink(id, float(g_BlinkRange), dest))
	{
		g_NextBlink[id] = now + 1.0;
		show_hint(id, "ZPRU_MODE_SPY_H_NOSPOT", g_BlinkLimit - g_BlinkUsed[id]);
		return;
	}

	new Float:from[3], ifrom[3], ito[3];
	pev(id, pev_origin, from);
	FVecIVec(from, ifrom);
	FVecIVec(dest, ito);

	engfunc(EngFunc_SetOrigin, id, dest);
	set_pev(id, pev_velocity, Float:{0.0, 0.0, 0.0});

	fx_blink(ifrom);
	fx_blink(ito);
	zpru_fx_beam(ifrom, ito, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2], 12, 0, 4, 160);
	if (g_BlinkSound[0])
		emit_sound(id, CHAN_STATIC, g_BlinkSound, 1.0, ATTN_NORM, 0, PITCH_NORM);

	g_BlinkUsed[id]++;
	g_NextBlink[id] = now + g_BlinkCooldown;
	show_hint(id, "ZPRU_MODE_SPY_H_USED", g_BlinkLimit - g_BlinkUsed[id]);

	remove_task(id + TASK_READY);
	if (g_BlinkUsed[id] < g_BlinkLimit)
		set_task(g_BlinkCooldown, "task_ready", id + TASK_READY);
}

public task_ready(taskid)
{
	new id = taskid - TASK_READY;
	if (is_user_alive(id) && flag_get(g_IsSpy, id))
		show_hint(id, "ZPRU_MODE_SPY_H_READY", g_BlinkLimit - g_BlinkUsed[id]);
}

/* small hint in the low-centre HUD zone; every key takes one %d (charges left) */
show_hint(id, const key[], count)
{
	zpru_hud_set(ZPRU_ZONE_LOW_CENTRE, ZPRU_COLOR_HUMAN, 3.0);
	show_hudmessage(id, "%L", id, key, count);
}

/* ------------------------------------------------------------------ weapon */

/* the clip is remembered before the shot, so a real shot can be told from an empty-clip click */
public fw_Primary_Pre(weapon)
{
	new id = pev(weapon, pev_owner);
	if (id >= 1 && id <= g_MaxPlayers && flag_get(g_IsSpy, id))
		g_ClipBefore[id] = cs_get_weapon_ammo(weapon);
}

/* firing gives the spy away for a moment */
public fw_Primary_Post(weapon)
{
	new id = pev(weapon, pev_owner);
	if (id < 1 || id > g_MaxPlayers || !flag_get(g_IsSpy, id) || !is_user_alive(id))
		return;
	if (g_RevealOnFire && cs_get_weapon_ammo(weapon) < g_ClipBefore[id])
		reveal_spy(id);
}

/* ------------------------------------------------------------------ damage */

public fw_TakeDamage(victim, inflictor, attacker, Float:damage, damagebits)
{
	if (attacker < 1 || attacker > g_MaxPlayers || victim == attacker || !is_user_alive(attacker))
		return HAM_IGNORED;

	/* the spy's own shotgun hits a zombie harder */
	if (g_DamageMult != 1.0 && flag_get(g_IsSpy, attacker) && zp_core_is_zombie(victim)
		&& inflictor == attacker && get_user_weapon(attacker) == g_WeaponId)
	{
		SetHamParamFloat(4, damage * g_DamageMult);
		return HAM_HANDLED;
	}

	/* a zombie hits the spy: he flickers into view for a moment */
	if (flag_get(g_IsSpy, victim) && zp_core_is_zombie(attacker))
		reveal_spy(victim);

	return HAM_IGNORED;
}

public fw_Killed_Post(victim, attacker, shouldgib)
{
	if (flag_get(g_IsSpy, victim))
	{
		remove_task(victim + TASK_HIDE);
		remove_task(victim + TASK_READY);
	}
}

/* ----------------------------------------------------------------- effects */

fx_blink(const origin[3])
{
	zpru_fx_ring(origin, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2], 80, 5, 10);
	zpru_fx_flash(origin, g_FxColor[0], g_FxColor[1], g_FxColor[2], 30, 6, 25);
}

start_effects()
{
	zpru_screen_flash(0, g_FxColor[0], g_FxColor[1], g_FxColor[2], g_FlashAlpha);
	if (g_PlaySounds)
		zpru_mode_play_sound(g_Sounds);
	if (g_ShowHud)
	{
		new name[32];
		get_user_name(g_Target, name, charsmax(name));
		zpru_mode_notice("ZPRU_MODE_SPY_NOTICE", name, ZPRU_COLOR_HUMAN);
	}
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_MODE_SPY_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_MODE_SPY_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new arg[16];
	read_argv(1, arg, charsmax(arg));

	if (equali(arg, "start"))
	{
		if (g_ModeId < 0)
			console_print(id, "%L", id, "ZPRU_MODE_SPY_T_NOREG");
		else if (zp_gamemodes_get_current() != ZP_NO_GAME_MODE)
			console_print(id, "%L", id, "ZPRU_MODE_SPY_T_BUSY");
		else
		{
			console_print(id, "%L", id, "ZPRU_MODE_SPY_T_STARTING");
			zp_gamemodes_start(g_ModeId);
		}
		return PLUGIN_HANDLED;
	}

	new yn[24], i, heroes;
	for (i = 1; i <= g_MaxPlayers; i++)
	{
		if (flag_get(g_IsSpy, i))
			heroes++;
	}

	console_print(id, "%L", id, "ZPRU_MODE_SPY_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_MODE_SPY_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_MODE_SPY_T_MODE", g_ZpName, g_ModeId, g_Chance, g_MinPlayers);
	console_print(id, "%L", id, "ZPRU_MODE_SPY_T_CURRENT", zp_gamemodes_get_current());
	yesno(id, bool:(g_Sprite != 0), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_MODE_SPY_T_SPRITE", g_SpriteName, yn);
	console_print(id, "%L", id, "ZPRU_MODE_SPY_T_LISTS", ArraySize(g_Models), ArraySize(g_Sounds));
	console_print(id, "%L", id, "ZPRU_MODE_SPY_T_WEAPON", g_WeaponName, g_WeaponId, g_DamageMult, g_InvisAlpha);
	console_print(id, "%L", id, "ZPRU_MODE_SPY_T_BLINK", g_BlinkLimit, g_BlinkCooldown, g_BlinkRange, g_BlinkSound);
	console_print(id, "%L", id, "ZPRU_MODE_SPY_T_HEROES", heroes);
	console_print(id, "%L", id, "ZPRU_MODE_SPY_T_HELP");
	return PLUGIN_HANDLED;
}
