/*
 * ZPRU Game Mode: Sniper v1.2
 * Один случайный человек становится Снайпером (AWP ×3 урона).
 * G (drop) = хук: луч в стену → притяжение. Нажал G ещё раз — отмена.
 * Config: configs/zpru_custom/mode_sniper.json
 * Test:   zpru_test_mode_sniper [start]
 */
#include <amxmodx>
#include <amxmisc>
#include <fun>
#include <cstrike>
#include <fakemeta>
#include <fakemeta_util>
#include <hamsandwich>
#include <cs_ham_bots_api>
#include <cs_maxspeed_api>
#include <cs_player_models_api>
#include <zp50_core>
#include <zp50_gamemodes>
#include <zp50_deathmatch>
#include <zpru_mode>
#include <zpru_fx>

#define PLUGIN_ID	"mode_sniper"
#define TASK_AURA	200
#define TASK_APPLY	300
#define TASK_HOOK	400

#define flag_get(%1,%2)		(%1 & (1 << (%2 & 31)))
#define flag_set(%1,%2)		%1 |= (1 << (%2 & 31))
#define flag_unset(%1,%2)	%1 &= ~(1 << (%2 & 31))

const Float:AURA_INTERVAL = 0.2;
const Float:APPLY_DELAY = 0.1;
const Float:HOOK_INTERVAL = 0.05;

new g_ZpName[32] = "Sniper Mode";
new g_Chance = 20, g_MinPlayers = 0;
new bool:g_AllowRespawn = false, bool:g_ShowHud = true, bool:g_PlaySounds = true;
new g_Health = 0, g_HealthPerPlayer = 100;
new Float:g_Speed = 0.95, Float:g_Gravity = 0.75;
new g_WeaponName[24] = "weapon_awp";
new g_WeaponId = CSW_AWP, g_BpAmmo = 30;
new bool:g_WeaponLock = true, bool:g_OneShot = false;
new Float:g_DamageMult = 3.0;
new bool:g_Glow = true, g_GlowAmount = 15;
new bool:g_Aura = true, g_AuraRadius = 20;
new bool:g_Beam = true, bool:g_KillFx = true;
new g_FlashAlpha = 60;
new g_FxColor[3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new bool:g_CfgOk;
new Array:g_Models, g_Sounds;

new bool:g_HookEnabled = true;
new Float:g_HookRange = 600.0;
new Float:g_HookSpeed = 600.0;
new Float:g_HookStopDist = 60.0;
new Float:g_HookCooldown = 3.0;

new g_ModeId = ZP_INVALID_GAME_MODE;
new g_Sprite;
new g_Target;
new g_IsSniper;
new bool:g_PrevAllowInfect = true;
new g_MaxPlayers;

new Float:g_HookPoint[33][3];
new bool:g_HookActive[33];
new Float:g_NextHook[33];

public plugin_precache()
{
	register_plugin("ZPRU Mode: Sniper", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);

	g_MaxPlayers = get_maxplayers();
	g_Models = ArrayCreate(32);
	g_Sounds = ArrayCreate(64);
	zpru_ui_color(ZPRU_COLOR_REWARD, g_FxColor[0], g_FxColor[1], g_FxColor[2]);

	load_config();
	precache_resources();

	g_ModeId = zp_gamemodes_register(g_ZpName);
	log_amx("[SNIPER] precache mode_id=%d hook_enabled=%d", g_ModeId, g_HookEnabled);
}

public plugin_init()
{
	RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage");
	RegisterHamBots(Ham_TakeDamage, "fw_TakeDamage");
	RegisterHam(Ham_Killed, "player", "fw_Killed_Post", 1);
	RegisterHamBots(Ham_Killed, "fw_Killed_Post", 1);
	RegisterHam(Ham_Touch, "weaponbox", "fw_TouchWeapon");
	RegisterHam(Ham_Touch, "armoury_entity", "fw_TouchWeapon");
	RegisterHam(Ham_Touch, "weapon_shield", "fw_TouchWeapon");

	/* G = drop → хук */
	register_clcmd("drop", "clcmd_drop");

	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
	log_amx("[SNIPER] init done, drop->clcmd_drop registered");
}

load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON) json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_MODE_SNIPER_LOG_NOCONF", "mode_sniper.json");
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

	zpru_cfg_int(j, "sniper.health", g_Health);
	zpru_cfg_int(j, "sniper.health_per_player", g_HealthPerPlayer);
	zpru_cfg_float(j, "sniper.speed", g_Speed);
	zpru_cfg_float(j, "sniper.gravity", g_Gravity);
	zpru_cfg_str(j, "sniper.weapon", g_WeaponName, charsmax(g_WeaponName));
	zpru_cfg_int(j, "sniper.bp_ammo", g_BpAmmo);
	zpru_cfg_bool(j, "sniper.weapon_lock", g_WeaponLock);
	zpru_cfg_bool(j, "sniper.one_shot", g_OneShot);
	zpru_cfg_float(j, "sniper.damage_mult", g_DamageMult);
	zpru_cfg_list(j, "sniper.models", g_Models);

	zpru_cfg_bool(j, "hook.enabled", g_HookEnabled);
	zpru_cfg_float(j, "hook.range", g_HookRange);
	zpru_cfg_float(j, "hook.speed", g_HookSpeed);
	zpru_cfg_float(j, "hook.stop_distance", g_HookStopDist);
	zpru_cfg_float(j, "hook.cooldown", g_HookCooldown);

	zpru_cfg_bool(j, "fx.glow", g_Glow);
	zpru_cfg_int(j, "fx.glow_amount", g_GlowAmount);
	zpru_cfg_bool(j, "fx.aura", g_Aura);
	zpru_cfg_int(j, "fx.aura_radius", g_AuraRadius);
	zpru_cfg_bool(j, "fx.beam", g_Beam);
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
	if (g_Speed <= 0.0) g_Speed = 1.0;
	if (g_HookRange < 100.0) g_HookRange = 100.0;
	if (g_HookSpeed < 100.0) g_HookSpeed = 100.0;
	if (g_HookStopDist < 20.0) g_HookStopDist = 20.0;
	if (g_HookCooldown < 0.5) g_HookCooldown = 0.5;
	g_WeaponId = get_weaponid(g_WeaponName);
	if (!g_WeaponId)
	{
		copy(g_WeaponName, charsmax(g_WeaponName), "weapon_awp");
		g_WeaponId = CSW_AWP;
	}
	if (!ArraySize(g_Models))
	{
		ArrayPushString(g_Models, "leet");
		ArrayPushString(g_Models, "sas");
	}
}

precache_resources()
{
	if (g_SpriteName[0] && file_exists(g_SpriteName))
		g_Sprite = precache_model(g_SpriteName);
	zpru_mode_precache_models(g_Models);
	zpru_mode_precache_sounds(g_Sounds);
}

/* ZP forwards */
public zp_fw_deathmatch_respawn_pre(id)
{
	if (zp_gamemodes_get_current() != g_ModeId) return PLUGIN_CONTINUE;
	return g_AllowRespawn ? PLUGIN_CONTINUE : PLUGIN_HANDLED;
}
public zp_fw_core_spawn_post(id)
{
	if (flag_get(g_IsSniper, id)) clear_sniper(id);
	if (zp_gamemodes_get_current() == g_ModeId)
		zp_core_respawn_as_zombie(id, false);
}
public zp_fw_gamemodes_choose_pre(game_mode_id, skipchecks)
{
	if (game_mode_id != g_ModeId) return PLUGIN_CONTINUE;
	return zpru_mode_roll(g_Chance, g_MinPlayers, skipchecks);
}
public zp_fw_gamemodes_choose_post(game_mode_id, target_player)
{
	if (game_mode_id != g_ModeId) return;
	g_Target = (target_player == RANDOM_TARGET_PLAYER) ? zpru_random_alive() : target_player;
}
public zp_fw_gamemodes_start(game_mode_id)
{
	if (game_mode_id != g_ModeId || !is_user_alive(g_Target)) return;

	g_PrevAllowInfect = bool:zp_gamemodes_get_allow_infect();
	zp_gamemodes_set_allow_infect(false);

	flag_set(g_IsSniper, g_Target);
	zp_core_force_cure(g_Target);
	set_task(APPLY_DELAY, "task_apply", g_Target + TASK_APPLY);

	new id;
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_alive(id) || flag_get(g_IsSniper, id) || zp_core_is_zombie(id))
			continue;
		zp_core_infect(id);
	}
	start_effects();
}
public zp_fw_gamemodes_end(game_mode_id)
{
	if (game_mode_id != g_ModeId) return;
	zp_gamemodes_set_allow_infect(g_PrevAllowInfect);
	for (new id = 1; id <= g_MaxPlayers; id++)
	{
		if (flag_get(g_IsSniper, id)) clear_sniper(id);
		stop_hook(id);
	}
}
public zp_fw_core_cure_post(id, attacker)
{
	if (flag_get(g_IsSniper, id)) apply_sniper(id);
}
public zp_fw_core_infect(id, attacker)
{
	if (flag_get(g_IsSniper, id)) clear_sniper(id);
}
public client_disconnected(id)
{
	if (flag_get(g_IsSniper, id)) clear_sniper(id);
	stop_hook(id);
}

public task_apply(taskid) { apply_sniper(taskid - TASK_APPLY); }

apply_sniper(id)
{
	if (!is_user_alive(id) || !flag_get(g_IsSniper, id)) return;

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

	if (g_Glow)
		set_user_rendering(id, kRenderFxGlowShell, g_FxColor[0], g_FxColor[1], g_FxColor[2], kRenderNormal, g_GlowAmount);

	remove_task(id + TASK_AURA);
	if (g_Aura) set_task(AURA_INTERVAL, "task_aura", id + TASK_AURA, _, _, "b");

	log_amx("[SNIPER] apply id=%d hp=%d hook=%d", id, hp, g_HookEnabled);
}

clear_sniper(id)
{
	remove_task(id + TASK_AURA);
	remove_task(id + TASK_APPLY);
	if (g_Glow && is_user_connected(id)) set_user_rendering(id);
	flag_unset(g_IsSniper, id);
}

/* ============================================================
 * G (drop) — ХУК
 * Нажал G → луч в стену → притяжение.
 * Нажал G ещё раз → отмена.
 * ============================================================ */
public clcmd_drop(id)
{
	server_print("[SNIPER] clcmd_drop id=%d sniper=%d hook=%d", id, flag_get(g_IsSniper, id), g_HookEnabled);

	if (!is_user_alive(id)) return PLUGIN_CONTINUE;
	if (!flag_get(g_IsSniper, id)) return PLUGIN_CONTINUE;

	if (!g_HookEnabled)
	{
		if (g_WeaponLock) return PLUGIN_HANDLED;
		return PLUGIN_CONTINUE;
	}

	if (g_HookActive[id])
	{
		stop_hook(id);
		client_print(id, print_center, "Хук: отменён");
		return PLUGIN_HANDLED;
	}

	if (get_gametime() < g_NextHook[id])
	{
		client_print(id, print_center, "Хук перезаряжается (%.1f сек)", g_NextHook[id] - get_gametime());
		return PLUGIN_HANDLED;
	}

	start_hook(id);
	return PLUGIN_HANDLED;
}

start_hook(id)
{
	new Float:origin[3], Float:ofs[3], Float:ang[3], Float:fwd[3], Float:end[3];
	pev(id, pev_origin, origin);
	pev(id, pev_view_ofs, ofs);
	pev(id, pev_v_angle, ang);
	angle_vector(ang, ANGLEVECTOR_FORWARD, fwd);

	origin[0] += ofs[0];
	origin[1] += ofs[1];
	origin[2] += ofs[2];

	end[0] = origin[0] + fwd[0] * g_HookRange;
	end[1] = origin[1] + fwd[1] * g_HookRange;
	end[2] = origin[2] + fwd[2] * g_HookRange;

	engfunc(EngFunc_TraceLine, origin, end, IGNORE_MONSTERS, id, 0);
	new Float:frac;
	get_tr2(0, TR_flFraction, frac);
	if (frac >= 1.0)
	{
		client_print(id, print_center, "Хук: нет стены впереди");
		server_print("[SNIPER] hook id=%d NO WALL frac=%.2f", id, frac);
		return;
	}

	get_tr2(0, TR_vecEndPos, g_HookPoint[id]);
	g_HookActive[id] = true;
	g_NextHook[id] = get_gametime() + g_HookCooldown;

	server_print("[SNIPER] hook id=%d START point=(%.0f %.0f %.0f) frac=%.2f",
		id, g_HookPoint[id][0], g_HookPoint[id][1], g_HookPoint[id][2], frac);

	client_print(id, print_center, "Хук: притяжение");

	set_task(HOOK_INTERVAL, "task_hook", id + TASK_HOOK, _, _, "b");
}

public task_hook(taskid)
{
	new id = taskid - TASK_HOOK;
	if (!is_user_alive(id) || !flag_get(g_IsSniper, id) || !g_HookActive[id])
	{
		remove_task(taskid);
		g_HookActive[id] = false;
		return;
	}

	new Float:origin[3];
	pev(id, pev_origin, origin);

	new Float:dx = g_HookPoint[id][0] - origin[0];
	new Float:dy = g_HookPoint[id][1] - origin[1];
	new Float:dz = g_HookPoint[id][2] - origin[2];
	new Float:dist = floatsqroot(dx*dx + dy*dy + dz*dz);

	if (dist < g_HookStopDist)
	{
		stop_hook(id);
		server_print("[SNIPER] hook id=%d STOP reached (dist=%.0f)", id, dist);
		return;
	}

	new Float:vel[3];
	vel[0] = (dx / dist) * g_HookSpeed;
	vel[1] = (dy / dist) * g_HookSpeed;
	vel[2] = (dz / dist) * g_HookSpeed;
	set_pev(id, pev_velocity, vel);

	if (g_Sprite)
	{
		new from[3], to[3];
		FVecIVec(origin, from);
		FVecIVec(g_HookPoint[id], to);
		zpru_fx_beam(from, to, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2], 5, 0, 2, 200);
	}
}

stop_hook(id)
{
	remove_task(id + TASK_HOOK);
	g_HookActive[id] = false;
}

/* ============================================================
 * Weapon lock
 * ============================================================ */
public fw_TouchWeapon(weapon, id)
{
	if (g_WeaponLock && id >= 1 && id <= g_MaxPlayers && flag_get(g_IsSniper, id) && is_user_alive(id))
		return HAM_SUPERCEDE;
	return HAM_IGNORED;
}

/* ============================================================
 * Damage
 * ============================================================ */
public fw_TakeDamage(victim, inflictor, attacker, Float:damage, damagebits)
{
	if (attacker < 1 || attacker > g_MaxPlayers || victim == attacker)
		return HAM_IGNORED;
	if (!flag_get(g_IsSniper, attacker) || !is_user_alive(attacker) || !zp_core_is_zombie(victim))
		return HAM_IGNORED;
	if (inflictor != attacker || get_user_weapon(attacker) != g_WeaponId)
		return HAM_IGNORED;

	if (g_Beam)
		fx_beam(attacker, victim);

	if (g_OneShot)
	{
		ExecuteHamB(Ham_Killed, victim, attacker, 2);
		return HAM_SUPERCEDE;
	}

	SetHamParamFloat(4, damage * g_DamageMult);
	return HAM_HANDLED;
}

public fw_Killed_Post(victim, attacker, shouldgib)
{
	if (flag_get(g_IsSniper, victim)) remove_task(victim + TASK_AURA);
	if (g_KillFx && attacker >= 1 && attacker <= g_MaxPlayers && flag_get(g_IsSniper, attacker) && victim != attacker)
		fx_kill(victim);
}

/* ============================================================
 * Effects
 * ============================================================ */
public task_aura(taskid)
{
	new id = taskid - TASK_AURA;
	if (!is_user_alive(id)) { remove_task(taskid); return; }
	new origin[3];
	get_user_origin(id, origin);
	zpru_fx_aura(origin, g_FxColor[0], g_FxColor[1], g_FxColor[2], g_AuraRadius);
}

fx_beam(attacker, victim)
{
	new from[3], to[3];
	get_user_origin(attacker, from, 1);
	get_user_origin(victim, to);
	zpru_fx_beam(from, to, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
}

fx_kill(victim)
{
	new origin[3];
	get_user_origin(victim, origin);
	origin[2] -= 20;
	zpru_fx_ring(origin, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
	zpru_fx_sparks(origin);
	zpru_fx_flash(origin, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
}

start_effects()
{
	zpru_screen_flash(0, g_FxColor[0], g_FxColor[1], g_FxColor[2], g_FlashAlpha);
	if (g_PlaySounds) zpru_mode_play_sound(g_Sounds);
	if (g_ShowHud)
	{
		new name[32];
		get_user_name(g_Target, name, charsmax(name));
		zpru_mode_notice("ZPRU_MODE_SNIPER_NOTICE", name, ZPRU_COLOR_HUMAN);
	}
}

/* ============================================================
 * Test cmd
 * ============================================================ */
yesno(id, bool:value, out[], len)
{
	if (value) formatex(out, len, "%L", id, "ZPRU_MODE_SNIPER_YES");
	else formatex(out, len, "%L", id, "ZPRU_MODE_SNIPER_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED;

	new arg[16];
	read_argv(1, arg, charsmax(arg));

	if (equali(arg, "start"))
	{
		if (g_ModeId < 0) console_print(id, "%L", id, "ZPRU_MODE_SNIPER_T_NOREG");
		else if (zp_gamemodes_get_current() != ZP_NO_GAME_MODE) console_print(id, "%L", id, "ZPRU_MODE_SNIPER_T_BUSY");
		else { console_print(id, "%L", id, "ZPRU_MODE_SNIPER_T_STARTING"); zp_gamemodes_start(g_ModeId); }
		return PLUGIN_HANDLED;
	}

	new yn[24], i, snipers;
	for (i = 1; i <= g_MaxPlayers; i++)
		if (flag_get(g_IsSniper, i)) snipers++;

	console_print(id, "%L", id, "ZPRU_MODE_SNIPER_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_MODE_SNIPER_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_MODE_SNIPER_T_MODE", g_ZpName, g_ModeId, g_Chance, g_MinPlayers);
	console_print(id, "%L", id, "ZPRU_MODE_SNIPER_T_CURRENT", zp_gamemodes_get_current());
	console_print(id, "%L", id, "ZPRU_MODE_SNIPER_T_SNIPERS", snipers);
	console_print(id, "[Sniper] hook: enabled=%d range=%.0f speed=%.0f cd=%.1f",
		g_HookEnabled, g_HookRange, g_HookSpeed, g_HookCooldown);
	return PLUGIN_HANDLED;
}