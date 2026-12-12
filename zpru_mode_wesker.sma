/*
 * ZPRU Game Mode: Wesker
 * One random human becomes Wesker: a fast, sharp-shooting hero with a Desert Eagle that hits much harder
 * than normal. Every kill refills his clip and heals him. Everyone else is a zombie.
 * Effects are drawn by code and reuse ONE stock sprite (sprites/ledglow.spr): no custom files.
 * Config : configs/zpru_custom/mode_wesker.json
 * Lang   : data/lang/zpru_custom/zpru_mode_wesker.txt
 * Test   : zpru_test_mode_wesker  (status) | zpru_test_mode_wesker start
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

#define PLUGIN_ID	"mode_wesker"
#define TASK_AURA	1800
#define TASK_APPLY	1900

#define flag_get(%1,%2)		(%1 & (1 << (%2 & 31)))
#define flag_set(%1,%2)		%1 |= (1 << (%2 & 31))
#define flag_unset(%1,%2)	%1 &= ~(1 << (%2 & 31))

/* cosmetic timings only (not balance) */
const Float:AURA_INTERVAL = 0.2;
const Float:APPLY_DELAY = 0.1;

/* ---- config (defaults are used when mode_wesker.json or a key is missing) ---- */
new g_ZpName[32] = "Wesker Mode";
new g_Chance = 20, g_MinPlayers = 0;
new bool:g_AllowRespawn = false, bool:g_ShowHud = true, bool:g_PlaySounds = true;
new g_Health = 0, g_HealthPerPlayer = 100;
new Float:g_Speed = 1.1, Float:g_Gravity = 0.9, Float:g_DamageMult = 2.5;
new g_WeaponName[24] = "weapon_deagle";
new g_WeaponId = CSW_DEAGLE, g_BpAmmo = 35;
new bool:g_WeaponLock = true;
new g_ClipSize = 7, g_HealOnKill = 25;
new bool:g_RefillOnKill = true;
new bool:g_Glow = true, g_GlowAmount = 15;
new bool:g_Aura = true, g_AuraRadius = 40;
new bool:g_Tracer = true, bool:g_KillFx = true;
new g_FlashAlpha = 60;
new g_FxColor[3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new bool:g_CfgOk;
new Array:g_Models, Array:g_Sounds;

/* ---- state ---- */
new g_ModeId = ZP_INVALID_GAME_MODE;
new g_Sprite;
new g_Target;
new g_IsWesker;
new g_MaxPlayers;
new g_ClipBefore[33], g_MaxHp[33];
new bool:g_PrevAllowInfect = true;

public plugin_precache()
{
	register_plugin("ZPRU Mode: Wesker", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);

	g_MaxPlayers = get_maxplayers();
	g_Models = ArrayCreate(32);
	g_Sounds = ArrayCreate(64);
	zpru_ui_color(ZPRU_COLOR_WARNING, g_FxColor[0], g_FxColor[1], g_FxColor[2]);

	load_config();

	if (g_SpriteName[0] && file_exists(g_SpriteName))
		g_Sprite = precache_model(g_SpriteName);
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
		log_amx("%L", LANG_SERVER, "ZPRU_MODE_WESKER_LOG_NOCONF", "mode_wesker.json");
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

	zpru_cfg_int(j, "wesker.health", g_Health);
	zpru_cfg_int(j, "wesker.health_per_player", g_HealthPerPlayer);
	zpru_cfg_float(j, "wesker.speed", g_Speed);
	zpru_cfg_float(j, "wesker.gravity", g_Gravity);
	zpru_cfg_float(j, "wesker.damage_mult", g_DamageMult);
	zpru_cfg_str(j, "wesker.weapon", g_WeaponName, charsmax(g_WeaponName));
	zpru_cfg_int(j, "wesker.bp_ammo", g_BpAmmo);
	zpru_cfg_bool(j, "wesker.weapon_lock", g_WeaponLock);
	zpru_cfg_int(j, "wesker.clip_size", g_ClipSize);
	zpru_cfg_bool(j, "wesker.refill_on_kill", g_RefillOnKill);
	zpru_cfg_int(j, "wesker.heal_on_kill", g_HealOnKill);
	zpru_cfg_list(j, "wesker.models", g_Models);

	zpru_cfg_bool(j, "fx.glow", g_Glow);
	zpru_cfg_int(j, "fx.glow_amount", g_GlowAmount);
	zpru_cfg_bool(j, "fx.aura", g_Aura);
	zpru_cfg_int(j, "fx.aura_radius", g_AuraRadius);
	zpru_cfg_bool(j, "fx.tracer", g_Tracer);
	zpru_cfg_bool(j, "fx.kill_fx", g_KillFx);
	zpru_cfg_int(j, "fx.start_flash_alpha", g_FlashAlpha);
	zpru_cfg_str(j, "fx.sprite", g_SpriteName, charsmax(g_SpriteName));

	new cname[16];
	zpru_cfg_str(j, "fx.color", cname, charsmax(cname));
	zpru_color_by_name(cname, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
	json_free(j);

	g_GlowAmount = clamp(g_GlowAmount, 0, zpru_ui_glow_max());
	g_AuraRadius = clamp(g_AuraRadius, 1, 255);
	g_FlashAlpha = clamp(g_FlashAlpha, 0, 255);
	g_BpAmmo = clamp(g_BpAmmo, 0, 250);
	g_ClipSize = clamp(g_ClipSize, 1, 100);
	g_HealOnKill = max(g_HealOnKill, 0);
	if (g_Speed <= 0.0)
		g_Speed = 1.0;
	g_WeaponId = get_weaponid(g_WeaponName);
	if (!g_WeaponId)
	{
		copy(g_WeaponName, charsmax(g_WeaponName), "weapon_deagle");
		g_WeaponId = CSW_DEAGLE;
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
	if (flag_get(g_IsWesker, id))
		clear_wesker(id);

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

	/* zombies hurt the gunner instead of infecting him; the old value is restored when the mode ends */
	g_PrevAllowInfect = bool:zp_gamemodes_get_allow_infect();
	zp_gamemodes_set_allow_infect(false);

	/* force_cure fires zp_fw_core_cure_post, where the gunner kit is applied */
	flag_set(g_IsWesker, g_Target);
	zp_core_force_cure(g_Target);
	set_task(APPLY_DELAY, "task_apply", g_Target + TASK_APPLY);

	new id;
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_alive(id) || flag_get(g_IsWesker, id) || zp_core_is_zombie(id))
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
		if (flag_get(g_IsWesker, id))
			clear_wesker(id);
	}
}

public zp_fw_core_cure_post(id, attacker)
{
	if (flag_get(g_IsWesker, id))
		apply_wesker(id);
}

public zp_fw_core_infect(id, attacker)
{
	if (flag_get(g_IsWesker, id))
		clear_wesker(id);
}

public client_disconnected(id)
{
	if (flag_get(g_IsWesker, id))
		clear_wesker(id);
}

/* ------------------------------------------------------------- gunner kit */

public task_apply(taskid)
{
	/* second pass: another plugin loaded later may have changed health/model after force_cure */
	apply_wesker(taskid - TASK_APPLY);
}

apply_wesker(id)
{
	if (!is_user_alive(id) || !flag_get(g_IsWesker, id))
		return;

	new hp = (g_Health > 0) ? g_Health : g_HealthPerPlayer * zpru_alive_count();
	set_user_health(id, hp);
	g_MaxHp[id] = hp;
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

	if (g_Glow)
		set_user_rendering(id, kRenderFxGlowShell, g_FxColor[0], g_FxColor[1], g_FxColor[2], kRenderNormal, g_GlowAmount);

	remove_task(id + TASK_AURA);
	if (g_Aura)
		set_task(AURA_INTERVAL, "task_aura", id + TASK_AURA, _, _, "b");
}

clear_wesker(id)
{
	remove_task(id + TASK_AURA);
	remove_task(id + TASK_APPLY);
	if (g_Glow && is_user_connected(id))
		set_user_rendering(id);
	flag_unset(g_IsWesker, id);
}

public clcmd_drop(id)
{
	if (g_WeaponLock && flag_get(g_IsWesker, id))
		return PLUGIN_HANDLED;
	return PLUGIN_CONTINUE;
}

public fw_TouchWeapon(weapon, id)
{
	if (g_WeaponLock && id >= 1 && id <= g_MaxPlayers && flag_get(g_IsWesker, id) && is_user_alive(id))
		return HAM_SUPERCEDE;
	return HAM_IGNORED;
}

/* ------------------------------------------------------------------ weapon */

/* the clip is remembered before the shot, so a real shot can be told from an empty-clip click */
public fw_Primary_Pre(weapon)
{
	new id = pev(weapon, pev_owner);
	if (id >= 1 && id <= g_MaxPlayers && flag_get(g_IsWesker, id))
		g_ClipBefore[id] = cs_get_weapon_ammo(weapon);
}

public fw_Primary_Post(weapon)
{
	new id = pev(weapon, pev_owner);
	if (id < 1 || id > g_MaxPlayers || !flag_get(g_IsWesker, id) || !is_user_alive(id))
		return;

	/* no ammo used = no shot */
	if (g_Tracer && cs_get_weapon_ammo(weapon) < g_ClipBefore[id])
		fx_tracer(id);
}

/* ------------------------------------------------------------------ damage */

public fw_TakeDamage(victim, inflictor, attacker, Float:damage, damagebits)
{
	if (g_DamageMult == 1.0 || attacker < 1 || attacker > g_MaxPlayers || victim == attacker)
		return HAM_IGNORED;
	if (!flag_get(g_IsWesker, attacker) || !is_user_alive(attacker) || !zp_core_is_zombie(victim))
		return HAM_IGNORED;
	/* only the gunner's own weapon, not grenades or other entities */
	if (inflictor != attacker || get_user_weapon(attacker) != g_WeaponId)
		return HAM_IGNORED;

	SetHamParamFloat(4, damage * g_DamageMult);
	return HAM_HANDLED;
}

public fw_Killed_Post(victim, attacker, shouldgib)
{
	if (flag_get(g_IsWesker, victim))
		remove_task(victim + TASK_AURA);

	if (attacker < 1 || attacker > g_MaxPlayers || victim == attacker || !flag_get(g_IsWesker, attacker) || !is_user_alive(attacker))
		return;

	if (g_KillFx)
		fx_kill(victim);
	reward_kill(attacker);
}

/* a kill refills the clip and heals a little (never above his starting health) */
reward_kill(id)
{
	if (g_RefillOnKill && get_user_weapon(id) == g_WeaponId)
	{
		new ent = cs_get_user_weapon_entity(id);
		if (pev_valid(ent))
			cs_set_weapon_ammo(ent, g_ClipSize);
	}
	if (g_HealOnKill > 0)
		set_user_health(id, min(get_user_health(id) + g_HealOnKill, g_MaxHp[id]));
}

/* ----------------------------------------------------------------- effects */

public task_aura(taskid)
{
	new id = taskid - TASK_AURA;
	if (!is_user_alive(id))
	{
		remove_task(taskid);
		return;
	}
	new origin[3];
	get_user_origin(id, origin);
	zpru_fx_aura(origin, g_FxColor[0], g_FxColor[1], g_FxColor[2], g_AuraRadius);
}

/* a short glowing bolt from the gun to where the shot lands, with sparks at the impact */
fx_tracer(id)
{
	zpru_fx_tracer(id, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
}

/* ring + light flash where a zombie dies */
fx_kill(victim)
{
	new origin[3];
	get_user_origin(victim, origin);
	origin[2] -= 20;
	zpru_fx_ring(origin, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2], 100, 5, 12);
	zpru_fx_flash(origin, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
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
		zpru_mode_notice("ZPRU_MODE_WESKER_NOTICE", name, ZPRU_COLOR_WARNING);
	}
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_MODE_WESKER_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_MODE_WESKER_NO");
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
			console_print(id, "%L", id, "ZPRU_MODE_WESKER_T_NOREG");
		else if (zp_gamemodes_get_current() != ZP_NO_GAME_MODE)
			console_print(id, "%L", id, "ZPRU_MODE_WESKER_T_BUSY");
		else
		{
			console_print(id, "%L", id, "ZPRU_MODE_WESKER_T_STARTING");
			zp_gamemodes_start(g_ModeId);
		}
		return PLUGIN_HANDLED;
	}

	new yn[24], i, heroes;
	for (i = 1; i <= g_MaxPlayers; i++)
	{
		if (flag_get(g_IsWesker, i))
			heroes++;
	}

	console_print(id, "%L", id, "ZPRU_MODE_WESKER_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_MODE_WESKER_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_MODE_WESKER_T_MODE", g_ZpName, g_ModeId, g_Chance, g_MinPlayers);
	console_print(id, "%L", id, "ZPRU_MODE_WESKER_T_CURRENT", zp_gamemodes_get_current());
	yesno(id, bool:(g_Sprite != 0), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_MODE_WESKER_T_SPRITE", g_SpriteName, yn);
	console_print(id, "%L", id, "ZPRU_MODE_WESKER_T_LISTS", ArraySize(g_Models), ArraySize(g_Sounds));
	yesno(id, g_RefillOnKill, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_MODE_WESKER_T_WEAPON", g_WeaponName, g_WeaponId, g_DamageMult, yn, g_HealOnKill);
	console_print(id, "%L", id, "ZPRU_MODE_WESKER_T_HEROES", heroes);
	console_print(id, "%L", id, "ZPRU_MODE_WESKER_T_HELP");
	return PLUGIN_HANDLED;
}
