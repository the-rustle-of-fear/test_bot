/*
 * ZPRU Game Mode: NightCrawler
 * One random player becomes the NightCrawler: a nearly invisible zombie boss that can teleport (R) and
 * climb walls (hold E). It shows up for a moment when a human hits it. Everyone else is a human.
 * Effects are drawn by code and reuse ONE stock sprite (sprites/ledglow.spr): no custom files.
 * Config : configs/zpru_custom/mode_nightcrawler.json
 * Lang   : data/lang/zpru_custom/zpru_mode_nightcrawler.txt
 * Test   : zpru_test_mode_nightcrawler  (status) | zpru_test_mode_nightcrawler start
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
#include <cs_weap_models_api>
#include <cs_teams_api>
#include <zp50_core>
#include <zp50_gamemodes>
#include <zp50_deathmatch>
#include <zpru_mode>
#include <zpru_move>

#define PLUGIN_ID	"mode_nightcrawler"
#define TASK_AURA	600
#define TASK_APPLY	700
#define TASK_HIDE	800
#define TASK_READY	900

#define flag_get(%1,%2)		(%1 & (1 << (%2 & 31)))
#define flag_set(%1,%2)		%1 |= (1 << (%2 & 31))
#define flag_unset(%1,%2)	%1 &= ~(1 << (%2 & 31))

/* cosmetic timings only (not balance) */
const Float:AURA_INTERVAL = 0.2;
const Float:APPLY_DELAY = 0.1;

/* ---- config (defaults are used when mode_nightcrawler.json or a key is missing) ---- */
new g_ZpName[32] = "NightCrawler Mode";
new g_Chance = 20, g_MinPlayers = 0;
new bool:g_AllowRespawn = false, bool:g_ShowHud = true, bool:g_PlaySounds = true;
new g_Health = 0, g_HealthPerPlayer = 2000;
new Float:g_Speed = 1.05, Float:g_Gravity = 0.5, Float:g_DamageMult = 2.0;
new bool:g_KillExplode = true, bool:g_ImmuneFrost = true, bool:g_ImmuneFire = false;
new g_InvisAlpha = 15;
new Float:g_RevealTime = 1.3;
new g_TeleLimit = 3, g_TeleRange = 2000;
new Float:g_TeleCooldown = 10.0, Float:g_ClimbSpeed = 120.0;
new g_TeleSound[64] = "ambience/chimes.wav";
new g_ClawModel[64];
new bool:g_Aura = true;
new g_AuraRadius = 12, g_FlashAlpha = 60;
new g_FxColor[3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new bool:g_CfgOk;
new Array:g_Models, Array:g_Sounds;

/* ---- state ---- */
new g_ModeId = ZP_INVALID_GAME_MODE;
new g_Sprite;
new g_Target;
new g_IsCrawler;
new g_MaxPlayers;
new g_TeleUsed[33];
new Float:g_NextBlink[33];
new bool:g_PrevAllowInfect = true;

public plugin_precache()
{
	register_plugin("ZPRU Mode: NightCrawler", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);

	g_MaxPlayers = get_maxplayers();
	g_Models = ArrayCreate(32);
	g_Sounds = ArrayCreate(64);
	zpru_ui_color(ZPRU_COLOR_ZOMBIE, g_FxColor[0], g_FxColor[1], g_FxColor[2]);

	load_config();

	if (g_SpriteName[0] && file_exists(g_SpriteName))
		g_Sprite = precache_model(g_SpriteName);
	if (g_ClawModel[0])
	{
		if (file_exists(g_ClawModel))
			precache_model(g_ClawModel);
		else
			g_ClawModel[0] = 0;
	}
	if (g_TeleSound[0])
	{
		new path[80];
		formatex(path, charsmax(path), "sound/%s", g_TeleSound);
		if (file_exists(path))
			precache_sound(g_TeleSound);
		else
			g_TeleSound[0] = 0;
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
	RegisterHam(Ham_Killed, "player", "fw_Killed");
	RegisterHamBots(Ham_Killed, "fw_Killed");
	register_forward(FM_PlayerPreThink, "fw_PreThink");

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
		log_amx("%L", LANG_SERVER, "ZPRU_MODE_NIGHTCRAWLER_LOG_NOCONF", "mode_nightcrawler.json");
		ArrayPushString(g_Models, "guerilla");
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

	zpru_cfg_int(j, "crawler.health", g_Health);
	zpru_cfg_int(j, "crawler.health_per_player", g_HealthPerPlayer);
	zpru_cfg_float(j, "crawler.speed", g_Speed);
	zpru_cfg_float(j, "crawler.gravity", g_Gravity);
	zpru_cfg_float(j, "crawler.damage_mult", g_DamageMult);
	zpru_cfg_bool(j, "crawler.kill_explode", g_KillExplode);
	zpru_cfg_bool(j, "crawler.immune_frost", g_ImmuneFrost);
	zpru_cfg_bool(j, "crawler.immune_fire", g_ImmuneFire);
	zpru_cfg_int(j, "crawler.invisibility_alpha", g_InvisAlpha);
	zpru_cfg_float(j, "crawler.reveal_time", g_RevealTime);
	zpru_cfg_int(j, "crawler.teleport_limit", g_TeleLimit);
	zpru_cfg_float(j, "crawler.teleport_cooldown", g_TeleCooldown);
	zpru_cfg_int(j, "crawler.teleport_range", g_TeleRange);
	zpru_cfg_str(j, "crawler.teleport_sound", g_TeleSound, charsmax(g_TeleSound));
	zpru_cfg_float(j, "crawler.climb_speed", g_ClimbSpeed);
	zpru_cfg_str(j, "crawler.claw_model", g_ClawModel, charsmax(g_ClawModel));
	zpru_cfg_list(j, "crawler.models", g_Models);

	zpru_cfg_bool(j, "fx.aura", g_Aura);
	zpru_cfg_int(j, "fx.aura_radius", g_AuraRadius);
	zpru_cfg_int(j, "fx.start_flash_alpha", g_FlashAlpha);
	zpru_cfg_str(j, "fx.sprite", g_SpriteName, charsmax(g_SpriteName));

	new cname[16];
	zpru_cfg_str(j, "fx.color", cname, charsmax(cname));
	zpru_color_by_name(cname, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
	json_free(j);

	g_InvisAlpha = clamp(g_InvisAlpha, 0, 255);
	g_AuraRadius = clamp(g_AuraRadius, 1, 255);
	g_FlashAlpha = clamp(g_FlashAlpha, 0, 255);
	g_TeleLimit = max(g_TeleLimit, 0);
	g_TeleRange = clamp(g_TeleRange, 128, 8000);
	if (g_Speed <= 0.0)
		g_Speed = 1.0;
	if (!ArraySize(g_Models))
		ArrayPushString(g_Models, "guerilla");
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
	if (flag_get(g_IsCrawler, id))
		clear_crawler(id);

	/* during this mode a respawned player always comes back as a human */
	if (zp_gamemodes_get_current() == g_ModeId)
		zp_core_respawn_as_zombie(id, false);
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

	/* the crawler hurts instead of infecting; the old value is restored when the mode ends */
	g_PrevAllowInfect = bool:zp_gamemodes_get_allow_infect();
	zp_gamemodes_set_allow_infect(false);

	/* force_infect fires zp_fw_core_infect_post, where the crawler kit is applied */
	flag_set(g_IsCrawler, g_Target);
	zp_core_force_infect(g_Target);
	set_task(APPLY_DELAY, "task_apply", g_Target + TASK_APPLY);

	new id;
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (is_user_alive(id) && !flag_get(g_IsCrawler, id))
			cs_set_player_team(id, CS_TEAM_CT);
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
		if (flag_get(g_IsCrawler, id))
			clear_crawler(id);
	}
}

public zp_fw_core_infect_post(id, attacker)
{
	if (flag_get(g_IsCrawler, id))
		apply_crawler(id);
}

public zp_fw_core_cure(id, attacker)
{
	if (flag_get(g_IsCrawler, id))
		clear_crawler(id);
}

/* grenade forwards of ZP: declared here without the include, so the grenade plugins stay optional */
public zp_fw_grenade_frost_pre(id)
{
	if (g_ImmuneFrost && flag_get(g_IsCrawler, id))
		return PLUGIN_HANDLED;
	return PLUGIN_CONTINUE;
}

public zp_fw_grenade_fire_pre(id)
{
	if (g_ImmuneFire && flag_get(g_IsCrawler, id))
		return PLUGIN_HANDLED;
	return PLUGIN_CONTINUE;
}

public client_disconnected(id)
{
	if (flag_get(g_IsCrawler, id))
		clear_crawler(id);
}

/* ------------------------------------------------------------ crawler kit */

public task_apply(taskid)
{
	/* second pass: the zombie class plugin may have changed health/model/speed after force_infect */
	apply_crawler(taskid - TASK_APPLY);
}

apply_crawler(id)
{
	if (!is_user_alive(id) || !flag_get(g_IsCrawler, id))
		return;

	new hp = (g_Health > 0) ? g_Health : g_HealthPerPlayer * zpru_alive_count();
	set_user_health(id, hp);
	set_user_gravity(id, g_Gravity);
	cs_set_player_maxspeed(id, g_Speed, true);

	new model[32];
	ArrayGetString(g_Models, random_num(0, ArraySize(g_Models) - 1), model, charsmax(model));
	cs_set_player_model(id, model);
	if (g_ClawModel[0])
		cs_set_player_view_model(id, CSW_KNIFE, g_ClawModel);

	g_TeleUsed[id] = 0;
	g_NextBlink[id] = 0.0;
	hide_crawler(id);

	remove_task(id + TASK_AURA);
	if (g_Aura)
		set_task(AURA_INTERVAL, "task_aura", id + TASK_AURA, _, _, "b");

	show_hint(id, "ZPRU_MODE_NIGHTCRAWLER_H_READY", g_TeleLimit);
}

clear_crawler(id)
{
	remove_task(id + TASK_AURA);
	remove_task(id + TASK_APPLY);
	remove_task(id + TASK_HIDE);
	remove_task(id + TASK_READY);
	if (is_user_connected(id))
		set_user_rendering(id);
	g_TeleUsed[id] = 0;
	flag_unset(g_IsCrawler, id);
}

/* nearly invisible: dark shell + low alpha. alpha 0 in the config = no stealth at all */
hide_crawler(id)
{
	if (g_InvisAlpha > 0)
		set_user_rendering(id, kRenderFxGlowShell, 20, 20, 20, kRenderTransAlpha, g_InvisAlpha);
}

reveal_crawler(id)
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
	if (is_user_alive(id) && flag_get(g_IsCrawler, id))
		hide_crawler(id);
}

/* ---------------------------------------------------------------- abilities */

public fw_PreThink(id)
{
	if (!flag_get(g_IsCrawler, id) || !is_user_alive(id))
		return FMRES_IGNORED;

	new buttons = pev(id, pev_button);
	if (buttons & IN_USE)
		zpru_move_climb(id, buttons, g_ClimbSpeed);

	/* teleport on the moment R is pressed */
	if ((buttons & IN_RELOAD) && !(pev(id, pev_oldbuttons) & IN_RELOAD))
		try_teleport(id);

	return FMRES_IGNORED;
}

try_teleport(id)
{
	new Float:now = get_gametime();
	if (now < g_NextBlink[id])
		return;
	if (g_TeleUsed[id] >= g_TeleLimit)
	{
		g_NextBlink[id] = now + 2.0;
		show_hint(id, "ZPRU_MODE_NIGHTCRAWLER_H_EMPTY", 0);
		return;
	}

	new Float:dest[3];
	if (!zpru_move_find_blink(id, float(g_TeleRange), dest))
	{
		g_NextBlink[id] = now + 1.0;
		show_hint(id, "ZPRU_MODE_NIGHTCRAWLER_H_NOSPOT", g_TeleLimit - g_TeleUsed[id]);
		return;
	}

	new Float:from[3], ifrom[3], ito[3];
	pev(id, pev_origin, from);
	FVecIVec(from, ifrom);
	FVecIVec(dest, ito);

	engfunc(EngFunc_SetOrigin, id, dest);
	set_pev(id, pev_velocity, Float:{0.0, 0.0, 0.0});

	/* departure and arrival: ring + flash, and a streak between them */
	fx_blink(ifrom);
	fx_blink(ito);
	zpru_fx_beam(ifrom, ito, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2], 12, 0, 4, 160);
	if (g_TeleSound[0])
		emit_sound(id, CHAN_STATIC, g_TeleSound, 1.0, ATTN_NORM, 0, PITCH_NORM);

	g_TeleUsed[id]++;
	g_NextBlink[id] = now + g_TeleCooldown;
	show_hint(id, "ZPRU_MODE_NIGHTCRAWLER_H_USED", g_TeleLimit - g_TeleUsed[id]);

	remove_task(id + TASK_READY);
	if (g_TeleUsed[id] < g_TeleLimit)
		set_task(g_TeleCooldown, "task_ready", id + TASK_READY);
}

public task_ready(taskid)
{
	new id = taskid - TASK_READY;
	if (is_user_alive(id) && flag_get(g_IsCrawler, id))
		show_hint(id, "ZPRU_MODE_NIGHTCRAWLER_H_READY", g_TeleLimit - g_TeleUsed[id]);
}

/* small hint in the low-centre HUD zone; every key takes one %d (charges left) */
show_hint(id, const key[], count)
{
	zpru_hud_set(ZPRU_ZONE_LOW_CENTRE, ZPRU_COLOR_ZOMBIE, 3.0);
	show_hudmessage(id, "%L", id, key, count);
}

/* ------------------------------------------------------------------ damage */

public fw_TakeDamage(victim, inflictor, attacker, Float:damage, damagebits)
{
	if (attacker < 1 || attacker > g_MaxPlayers || victim == attacker || !is_user_alive(attacker))
		return HAM_IGNORED;

	/* the crawler hits a human with its own claws: stronger hit */
	if (flag_get(g_IsCrawler, attacker) && !zp_core_is_zombie(victim) && inflictor == attacker)
	{
		SetHamParamFloat(4, damage * g_DamageMult);
		return HAM_HANDLED;
	}

	/* a human hits the crawler: it flickers into view for a moment */
	if (flag_get(g_IsCrawler, victim) && !zp_core_is_zombie(attacker))
		reveal_crawler(victim);

	return HAM_IGNORED;
}

public fw_Killed(victim, attacker, shouldgib)
{
	if (!flag_get(g_IsCrawler, victim))
		return HAM_IGNORED;

	new origin[3];
	get_user_origin(victim, origin);
	origin[2] -= 20;
	zpru_fx_ring(origin, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2], 250, 8, 20);
	zpru_fx_flash(origin, g_FxColor[0], g_FxColor[1], g_FxColor[2], 50, 10, 15);
	remove_task(victim + TASK_AURA);
	remove_task(victim + TASK_READY);

	if (g_KillExplode)
	{
		SetHamParamInteger(3, 2);
		return HAM_HANDLED;
	}
	return HAM_IGNORED;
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
		zpru_mode_notice("ZPRU_MODE_NIGHTCRAWLER_NOTICE", name, ZPRU_COLOR_ZOMBIE);
	}
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_MODE_NIGHTCRAWLER_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_MODE_NIGHTCRAWLER_NO");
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
			console_print(id, "%L", id, "ZPRU_MODE_NIGHTCRAWLER_T_NOREG");
		else if (zp_gamemodes_get_current() != ZP_NO_GAME_MODE)
			console_print(id, "%L", id, "ZPRU_MODE_NIGHTCRAWLER_T_BUSY");
		else
		{
			console_print(id, "%L", id, "ZPRU_MODE_NIGHTCRAWLER_T_STARTING");
			zp_gamemodes_start(g_ModeId);
		}
		return PLUGIN_HANDLED;
	}

	new yn[24], i, bosses;
	for (i = 1; i <= g_MaxPlayers; i++)
	{
		if (flag_get(g_IsCrawler, i))
			bosses++;
	}

	console_print(id, "%L", id, "ZPRU_MODE_NIGHTCRAWLER_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_MODE_NIGHTCRAWLER_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_MODE_NIGHTCRAWLER_T_MODE", g_ZpName, g_ModeId, g_Chance, g_MinPlayers);
	console_print(id, "%L", id, "ZPRU_MODE_NIGHTCRAWLER_T_CURRENT", zp_gamemodes_get_current());
	yesno(id, bool:(g_Sprite != 0), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_MODE_NIGHTCRAWLER_T_SPRITE", g_SpriteName, yn);
	console_print(id, "%L", id, "ZPRU_MODE_NIGHTCRAWLER_T_LISTS", ArraySize(g_Models), ArraySize(g_Sounds));
	console_print(id, "%L", id, "ZPRU_MODE_NIGHTCRAWLER_T_TELE", g_TeleLimit, g_TeleCooldown, g_TeleRange, g_TeleSound);
	console_print(id, "%L", id, "ZPRU_MODE_NIGHTCRAWLER_T_BOSSES", bosses);
	console_print(id, "%L", id, "ZPRU_MODE_NIGHTCRAWLER_T_HELP");
	return PLUGIN_HANDLED;
}
