/*
 * ZPRU Game Mode: Assassin
 * One random player becomes the Assassin: a fast, light, glowing zombie boss that kills a human with one touch
 * of its claws. Everyone else is a human. The map goes dark, lightning strikes where humans die.
 * Effects are drawn by code and reuse ONE stock sprite (sprites/ledglow.spr): no custom files.
 * Config : configs/zpru_custom/mode_assassin.json
 * Lang   : data/lang/zpru_custom/zpru_mode_assassin.txt
 * Test   : zpru_test_mode_assassin  (status) | zpru_test_mode_assassin start
 * Load order: after zpru_core and zp50_gamemodes, ABOVE zp50_ambience_sounds.
 */
#include <amxmodx>
#include <amxmisc>
#include <fun>
#include <cstrike>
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

#define PLUGIN_ID	"mode_assassin"
#define TASK_AURA	400
#define TASK_APPLY	500

#define flag_get(%1,%2)		(%1 & (1 << (%2 & 31)))
#define flag_set(%1,%2)		%1 |= (1 << (%2 & 31))
#define flag_unset(%1,%2)	%1 &= ~(1 << (%2 & 31))

/* cosmetic timings only (not balance) */
const Float:AURA_INTERVAL = 0.2;
const Float:APPLY_DELAY = 0.1;

/* ---- config (defaults are used when mode_assassin.json or a key is missing) ---- */
new g_ZpName[32] = "Assassin Mode";
new g_Chance = 20, g_MinPlayers = 0;
new bool:g_AllowRespawn = false, bool:g_ShowHud = true, bool:g_PlaySounds = true;
new g_Lighting[4] = "b";
new g_Health = 0, g_HealthPerPlayer = 2000;
new Float:g_Speed = 1.05, Float:g_Gravity = 0.5;
new bool:g_InstantKill = true, Float:g_DamageMult = 2.0;
new bool:g_KillExplode = true, bool:g_ImmuneFrost = true, bool:g_ImmuneFire = false;
new g_ClawModel[64];
new bool:g_Glow = true, g_GlowAmount = 15;
new bool:g_Aura = true, g_AuraRadius = 20;
new bool:g_Lightning = true;
new g_FlashAlpha = 60;
new g_FxColor[3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new bool:g_CfgOk;
new Array:g_Models, Array:g_Sounds;

/* ---- state ---- */
new g_ModeId = ZP_INVALID_GAME_MODE;
new g_Sprite;
new g_Target;
new g_IsAssassin;
new g_MaxPlayers;
new bool:g_PrevAllowInfect = true;
new g_PrevLighting[8];

public plugin_precache()
{
	register_plugin("ZPRU Mode: Assassin", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);

	g_MaxPlayers = get_maxplayers();
	g_Models = ArrayCreate(32);
	g_Sounds = ArrayCreate(64);
	zpru_ui_color(ZPRU_COLOR_WARNING, g_FxColor[0], g_FxColor[1], g_FxColor[2]);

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
		log_amx("%L", LANG_SERVER, "ZPRU_MODE_ASSASSIN_LOG_NOCONF", "mode_assassin.json");
		ArrayPushString(g_Models, "terror");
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
	zpru_cfg_str(j, "lighting", g_Lighting, charsmax(g_Lighting));

	zpru_cfg_int(j, "assassin.health", g_Health);
	zpru_cfg_int(j, "assassin.health_per_player", g_HealthPerPlayer);
	zpru_cfg_float(j, "assassin.speed", g_Speed);
	zpru_cfg_float(j, "assassin.gravity", g_Gravity);
	zpru_cfg_bool(j, "assassin.instant_kill", g_InstantKill);
	zpru_cfg_float(j, "assassin.damage_mult", g_DamageMult);
	zpru_cfg_bool(j, "assassin.kill_explode", g_KillExplode);
	zpru_cfg_bool(j, "assassin.immune_frost", g_ImmuneFrost);
	zpru_cfg_bool(j, "assassin.immune_fire", g_ImmuneFire);
	zpru_cfg_str(j, "assassin.claw_model", g_ClawModel, charsmax(g_ClawModel));
	zpru_cfg_list(j, "assassin.models", g_Models);

	zpru_cfg_bool(j, "fx.glow", g_Glow);
	zpru_cfg_int(j, "fx.glow_amount", g_GlowAmount);
	zpru_cfg_bool(j, "fx.aura", g_Aura);
	zpru_cfg_int(j, "fx.aura_radius", g_AuraRadius);
	zpru_cfg_bool(j, "fx.lightning", g_Lightning);
	zpru_cfg_int(j, "fx.start_flash_alpha", g_FlashAlpha);
	zpru_cfg_str(j, "fx.sprite", g_SpriteName, charsmax(g_SpriteName));

	new cname[16];
	zpru_cfg_str(j, "fx.color", cname, charsmax(cname));
	zpru_color_by_name(cname, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
	json_free(j);

	g_GlowAmount = clamp(g_GlowAmount, 0, zpru_ui_glow_max());
	g_AuraRadius = clamp(g_AuraRadius, 1, 255);
	g_FlashAlpha = clamp(g_FlashAlpha, 0, 255);
	if (g_Speed <= 0.0)
		g_Speed = 1.0;
	if (!ArraySize(g_Models))
		ArrayPushString(g_Models, "terror");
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
	if (flag_get(g_IsAssassin, id))
		clear_assassin(id);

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

	/* the assassin kills (or hurts) instead of infecting; the old value is restored when the mode ends */
	g_PrevAllowInfect = bool:zp_gamemodes_get_allow_infect();
	zp_gamemodes_set_allow_infect(false);

	/* force_infect fires zp_fw_core_infect_post, where the assassin kit is applied */
	flag_set(g_IsAssassin, g_Target);
	zp_core_force_infect(g_Target);
	set_task(APPLY_DELAY, "task_apply", g_Target + TASK_APPLY);

	new id;
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (is_user_alive(id) && !flag_get(g_IsAssassin, id))
			cs_set_player_team(id, CS_TEAM_CT);
	}

	zpru_mode_lighting_set(g_Lighting, g_PrevLighting, charsmax(g_PrevLighting));
	start_effects();
}

public zp_fw_gamemodes_end(game_mode_id)
{
	if (game_mode_id != g_ModeId)
		return;
	zp_gamemodes_set_allow_infect(g_PrevAllowInfect);
	zpru_mode_lighting_restore(g_PrevLighting);
	new id;
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (flag_get(g_IsAssassin, id))
			clear_assassin(id);
	}
}

public zp_fw_core_infect_post(id, attacker)
{
	if (flag_get(g_IsAssassin, id))
		apply_assassin(id);
}

public zp_fw_core_cure(id, attacker)
{
	if (flag_get(g_IsAssassin, id))
		clear_assassin(id);
}

/* grenade forwards of ZP: declared here without the include, so the grenade plugins stay optional */
public zp_fw_grenade_frost_pre(id)
{
	if (g_ImmuneFrost && flag_get(g_IsAssassin, id))
		return PLUGIN_HANDLED;
	return PLUGIN_CONTINUE;
}

public zp_fw_grenade_fire_pre(id)
{
	if (g_ImmuneFire && flag_get(g_IsAssassin, id))
		return PLUGIN_HANDLED;
	return PLUGIN_CONTINUE;
}

public client_disconnected(id)
{
	if (flag_get(g_IsAssassin, id))
		clear_assassin(id);
}

/* ------------------------------------------------------------ assassin kit */

public task_apply(taskid)
{
	/* second pass: the zombie class plugin may have changed health/model/speed after force_infect */
	apply_assassin(taskid - TASK_APPLY);
}

apply_assassin(id)
{
	if (!is_user_alive(id) || !flag_get(g_IsAssassin, id))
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

	if (g_Glow)
		set_user_rendering(id, kRenderFxGlowShell, g_FxColor[0], g_FxColor[1], g_FxColor[2], kRenderNormal, g_GlowAmount);

	remove_task(id + TASK_AURA);
	if (g_Aura)
		set_task(AURA_INTERVAL, "task_aura", id + TASK_AURA, _, _, "b");
}

clear_assassin(id)
{
	remove_task(id + TASK_AURA);
	remove_task(id + TASK_APPLY);
	if (g_Glow && is_user_connected(id))
		set_user_rendering(id);
	flag_unset(g_IsAssassin, id);
}

/* ------------------------------------------------------------------ damage */

public fw_TakeDamage(victim, inflictor, attacker, Float:damage, damagebits)
{
	if (attacker < 1 || attacker > g_MaxPlayers || victim == attacker)
		return HAM_IGNORED;
	if (!flag_get(g_IsAssassin, attacker) || !is_user_alive(attacker) || zp_core_is_zombie(victim))
		return HAM_IGNORED;
	/* only the assassin's own claws, not grenades or other entities */
	if (inflictor != attacker)
		return HAM_IGNORED;

	if (g_InstantKill)
	{
		ExecuteHamB(Ham_Killed, victim, attacker, 2);
		return HAM_SUPERCEDE;
	}

	SetHamParamFloat(4, damage * g_DamageMult);
	return HAM_HANDLED;
}

public fw_Killed(victim, attacker, shouldgib)
{
	new origin[3], bool:changed;

	if (flag_get(g_IsAssassin, victim))
	{
		remove_task(victim + TASK_AURA);
		get_user_origin(victim, origin);
		origin[2] -= 20;
		zpru_fx_ring(origin, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2], 250, 8, 20);
		zpru_fx_flash(origin, g_FxColor[0], g_FxColor[1], g_FxColor[2], 50, 10, 15);
		if (g_KillExplode)
		{
			SetHamParamInteger(3, 2);
			changed = true;
		}
	}

	if (g_Lightning && attacker >= 1 && attacker <= g_MaxPlayers && victim != attacker && flag_get(g_IsAssassin, attacker))
	{
		get_user_origin(victim, origin);
		origin[2] -= 26;
		zpru_fx_lightning(origin, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
	}

	return changed ? HAM_HANDLED : HAM_IGNORED;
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

start_effects()
{
	zpru_screen_flash(0, g_FxColor[0], g_FxColor[1], g_FxColor[2], g_FlashAlpha);
	if (g_PlaySounds)
		zpru_mode_play_sound(g_Sounds);
	if (g_ShowHud)
	{
		new name[32];
		get_user_name(g_Target, name, charsmax(name));
		zpru_mode_notice("ZPRU_MODE_ASSASSIN_NOTICE", name, ZPRU_COLOR_ZOMBIE);
	}
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_MODE_ASSASSIN_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_MODE_ASSASSIN_NO");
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
			console_print(id, "%L", id, "ZPRU_MODE_ASSASSIN_T_NOREG");
		else if (zp_gamemodes_get_current() != ZP_NO_GAME_MODE)
			console_print(id, "%L", id, "ZPRU_MODE_ASSASSIN_T_BUSY");
		else
		{
			console_print(id, "%L", id, "ZPRU_MODE_ASSASSIN_T_STARTING");
			zp_gamemodes_start(g_ModeId);
		}
		return PLUGIN_HANDLED;
	}

	new yn[24], light[8], i, bosses;
	for (i = 1; i <= g_MaxPlayers; i++)
	{
		if (flag_get(g_IsAssassin, i))
			bosses++;
	}
	if (cvar_exists("zp_lighting"))
		get_cvar_string("zp_lighting", light, charsmax(light));

	console_print(id, "%L", id, "ZPRU_MODE_ASSASSIN_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_MODE_ASSASSIN_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_MODE_ASSASSIN_T_MODE", g_ZpName, g_ModeId, g_Chance, g_MinPlayers);
	console_print(id, "%L", id, "ZPRU_MODE_ASSASSIN_T_CURRENT", zp_gamemodes_get_current());
	yesno(id, bool:(g_Sprite != 0), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_MODE_ASSASSIN_T_SPRITE", g_SpriteName, yn);
	console_print(id, "%L", id, "ZPRU_MODE_ASSASSIN_T_LISTS", ArraySize(g_Models), ArraySize(g_Sounds));
	yesno(id, bool:cvar_exists("zp_lighting"), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_MODE_ASSASSIN_T_LIGHT", g_Lighting, light, yn);
	console_print(id, "%L", id, "ZPRU_MODE_ASSASSIN_T_BOSSES", bosses);
	console_print(id, "%L", id, "ZPRU_MODE_ASSASSIN_T_HELP");
	return PLUGIN_HANDLED;
}
