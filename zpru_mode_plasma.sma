/*
 * ZPRU Game Mode: Plasma v1.1
 * One random human becomes the Plasma Gunner: a heavy hero with an M249 that never runs dry and
 * fires explosive plasma bolts. Each shot spawns a small explosion (sprite + ring + splash damage).
 * v1.1:
 *   - shot detection via client_PreThink + ammo check (Ham_Weapon_PrimaryAttack / PostThink were unreliable)
 *   - plasma impact uses engine traced end (get_user_origin 3) with fallback TraceLine for self-hit
 *   - explosion sound removed (M249 shot sound is what the player should hear)
 * Config : configs/zpru_custom/mode_plasma.json
 * Lang   : data/lang/zpru_custom/zpru_mode_plasma.txt
 * Test   : zpru_test_mode_plasma  (status) | zpru_test_mode_plasma start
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

#define PLUGIN_ID	"mode_plasma"
#define TASK_AURA	1000
#define TASK_APPLY	1100

#define flag_get(%1,%2)		(%1 & (1 << (%2 & 31)))
#define flag_set(%1,%2)		%1 |= (1 << (%2 & 31))
#define flag_unset(%1,%2)	%1 &= ~(1 << (%2 & 31))

const Float:AURA_INTERVAL = 0.2;
const Float:APPLY_DELAY = 0.1;

/* config */
new g_ZpName[32] = "Plasma Mode";
new g_Chance = 20, g_MinPlayers = 0;
new bool:g_AllowRespawn = false, bool:g_ShowHud = true, bool:g_PlaySounds = true;
new g_Health = 0, g_HealthPerPlayer = 100;
new Float:g_Speed = 0.95, Float:g_Gravity = 1.25, Float:g_DamageMult = 1.0;
new g_WeaponName[24] = "weapon_m249";
new g_WeaponId = CSW_M249, g_BpAmmo = 200;
new bool:g_WeaponLock = true, bool:g_UnlimitedClip = true;
new bool:g_Glow = true, g_GlowAmount = 15;
new bool:g_Aura = true, g_AuraRadius = 40;
new bool:g_Tracer = true, bool:g_KillFx = true;
new g_FlashAlpha = 60;
new g_FxColor[3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new bool:g_CfgOk;
new Array:g_Models, Array:g_Sounds;

/* explosive plasma rounds */
new g_ExploSprite;
new bool:g_ExplodeOnImpact = true;
new Float:g_ExplodeRadius = 100.0;
new g_ExplodeDamage = 20;

/* state */
new g_ModeId = ZP_INVALID_GAME_MODE;
new g_Sprite;
new g_Target;
new g_IsPlasma;
new g_MaxPlayers;
new g_ClipBefore[33];
new bool:g_PrevAllowInfect = true;

new g_RegenCap[33];
new Float:g_LastSlash[33];
new Float:g_LastStab[33];


public plugin_precache()
{
	register_plugin("ZPRU Mode: Plasma", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);

	g_MaxPlayers = get_maxplayers();
	g_Models = ArrayCreate(32);
	g_Sounds = ArrayCreate(64);
	zpru_ui_color(ZPRU_COLOR_HUMAN, g_FxColor[0], g_FxColor[1], g_FxColor[2]);

	load_config();

	if (g_SpriteName[0] && file_exists(g_SpriteName))
		g_Sprite = precache_model(g_SpriteName);
	if (file_exists("sprites/explode1.spr"))
		g_ExploSprite = precache_model("sprites/explode1.spr");

	zpru_mode_precache_models(g_Models);
	zpru_mode_precache_sounds(g_Sounds);

	g_ModeId = zp_gamemodes_register(g_ZpName);
}

public plugin_init()
{
	RegisterHam(Ham_TraceAttack, "player", "fw_TraceAttack");
	RegisterHamBots(Ham_TraceAttack, "fw_TraceAttack");
	RegisterHam(Ham_Killed, "player", "fw_Killed_Post", 1);
	RegisterHamBots(Ham_Killed, "fw_Killed_Post", 1);

	RegisterHam(Ham_Touch, "weaponbox", "fw_TouchWeapon");
	RegisterHam(Ham_Touch, "armoury_entity", "fw_TouchWeapon");
	RegisterHam(Ham_Touch, "weapon_shield", "fw_TouchWeapon");
	register_clcmd("drop", "clcmd_drop");

	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

/* config */
load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_MODE_PLASMA_LOG_NOCONF", "mode_plasma.json");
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

	zpru_cfg_int(j, "plasma.health", g_Health);
	zpru_cfg_int(j, "plasma.health_per_player", g_HealthPerPlayer);
	zpru_cfg_float(j, "plasma.speed", g_Speed);
	zpru_cfg_float(j, "plasma.gravity", g_Gravity);
	zpru_cfg_float(j, "plasma.damage_mult", g_DamageMult);
	zpru_cfg_str(j, "plasma.weapon", g_WeaponName, charsmax(g_WeaponName));
	zpru_cfg_int(j, "plasma.bp_ammo", g_BpAmmo);
	zpru_cfg_bool(j, "plasma.weapon_lock", g_WeaponLock);
	zpru_cfg_bool(j, "plasma.unlimited_clip", g_UnlimitedClip);
	zpru_cfg_list(j, "plasma.models", g_Models);

	zpru_cfg_bool(j, "fx.glow", g_Glow);
	zpru_cfg_int(j, "fx.glow_amount", g_GlowAmount);
	zpru_cfg_bool(j, "fx.aura", g_Aura);
	zpru_cfg_int(j, "fx.aura_radius", g_AuraRadius);
	zpru_cfg_bool(j, "fx.tracer", g_Tracer);
	zpru_cfg_bool(j, "fx.kill_fx", g_KillFx);
	zpru_cfg_bool(j, "fx.explode_on_impact", g_ExplodeOnImpact);
	zpru_cfg_float(j, "fx.explode_radius", g_ExplodeRadius);
	zpru_cfg_int(j, "fx.explode_damage", g_ExplodeDamage);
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
	g_ExplodeRadius = floatclamp(g_ExplodeRadius, 32.0, 500.0);
	g_ExplodeDamage = clamp(g_ExplodeDamage, 0, 200);
	if (g_Speed <= 0.0)
		g_Speed = 1.0;
	g_WeaponId = get_weaponid(g_WeaponName);
	if (!g_WeaponId)
	{
		copy(g_WeaponName, charsmax(g_WeaponName), "weapon_m249");
		g_WeaponId = CSW_M249;
	}
	if (!ArraySize(g_Models))
	{
		ArrayPushString(g_Models, "leet");
		ArrayPushString(g_Models, "sas");
	}
}

/* ZP forwards */
public zp_fw_deathmatch_respawn_pre(id)
{
	if (zp_gamemodes_get_current() != g_ModeId)
		return PLUGIN_CONTINUE;
	return g_AllowRespawn ? PLUGIN_CONTINUE : PLUGIN_HANDLED;
}
public zp_fw_core_spawn_post(id)
{
	if (flag_get(g_IsPlasma, id))
		clear_plasma(id);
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
	g_PrevAllowInfect = bool:zp_gamemodes_get_allow_infect();
	zp_gamemodes_set_allow_infect(false);
	flag_set(g_IsPlasma, g_Target);
	zp_core_force_cure(g_Target);
	set_task(APPLY_DELAY, "task_apply", g_Target + TASK_APPLY);
	new id;
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_alive(id) || flag_get(g_IsPlasma, id) || zp_core_is_zombie(id))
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
		if (flag_get(g_IsPlasma, id))
			clear_plasma(id);
}
public zp_fw_core_cure_post(id, attacker)
{
	if (flag_get(g_IsPlasma, id))
		apply_plasma(id);
}
public zp_fw_core_infect(id, attacker)
{
	if (flag_get(g_IsPlasma, id))
		clear_plasma(id);
}
public client_disconnected(id)
{
	if (flag_get(g_IsPlasma, id))
		clear_plasma(id);
}

/* gunner kit */
public task_apply(taskid)
{
	apply_plasma(taskid - TASK_APPLY);
}

apply_plasma(id)
{
	if (!is_user_alive(id) || !flag_get(g_IsPlasma, id))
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

	if (g_Glow)
		set_user_rendering(id, kRenderFxGlowShell, g_FxColor[0], g_FxColor[1], g_FxColor[2], kRenderNormal, g_GlowAmount);

	remove_task(id + TASK_AURA);
	if (g_Aura)
		set_task(AURA_INTERVAL, "task_aura", id + TASK_AURA, _, _, "b");

	g_ClipBefore[id] = 100;
}

clear_plasma(id)
{
	remove_task(id + TASK_AURA);
	remove_task(id + TASK_APPLY);
	if (g_Glow && is_user_connected(id))
		set_user_rendering(id);
	flag_unset(g_IsPlasma, id);
}

/* ================================================================
 * shot detection: engine client_PreThink + ammo check
 * M249 fires ~10/s, refills to 100 each shot, detect via ammo drop
 * ================================================================ */
public client_PreThink(id)
{
	if (id < 1 || id > g_MaxPlayers) return PLUGIN_CONTINUE;
	if (!flag_get(g_IsPlasma, id) || !is_user_alive(id)) return PLUGIN_CONTINUE;
	if (get_user_weapon(id) != g_WeaponId) return PLUGIN_CONTINUE;

	/* find our M249 entity in the inventory */
	new wEnt = 0;
	while ((wEnt = engfunc(EngFunc_FindEntityByString, wEnt, "classname", g_WeaponName)))
		if (pev(wEnt, pev_owner) == id) break;
	if (!pev_valid(wEnt)) return PLUGIN_CONTINUE;

	new ammo = cs_get_weapon_ammo(wEnt);

	/* ammo decreased -> shot was fired this tick */
	if (ammo < g_ClipBefore[id])
	{
		if (g_Tracer) fx_tracer(id);
		if (g_ExplodeOnImpact) fx_plasma_impact(id);
	}
	g_ClipBefore[id] = ammo;

	/* unlimited clip: refill after shot detection */
	if (g_UnlimitedClip && ammo < 100)
		cs_set_weapon_ammo(wEnt, 100);

	return PLUGIN_CONTINUE;
}

/* weapon helpers */
public clcmd_drop(id)
{
	if (g_WeaponLock && flag_get(g_IsPlasma, id))
		return PLUGIN_HANDLED;
	return PLUGIN_CONTINUE;
}
public fw_TouchWeapon(weapon, id)
{
	if (g_WeaponLock && id >= 1 && id <= g_MaxPlayers && flag_get(g_IsPlasma, id) && is_user_alive(id))
		return HAM_SUPERCEDE;
	return HAM_IGNORED;
}

/* damage */
public fw_TakeDamage(victim, inflictor, attacker, Float:damage, damagebits)
{
	if (g_DamageMult == 1.0 || attacker < 1 || attacker > g_MaxPlayers || victim == attacker)
		return HAM_IGNORED;
	if (!flag_get(g_IsPlasma, attacker) || !is_user_alive(attacker) || !zp_core_is_zombie(victim))
		return HAM_IGNORED;
	if (inflictor != attacker || get_user_weapon(attacker) != g_WeaponId)
		return HAM_IGNORED;

	SetHamParamFloat(4, damage * g_DamageMult);
	return HAM_HANDLED;
}

public fw_Killed_Post(victim, attacker, shouldgib)
{
	if (flag_get(g_IsPlasma, victim))
		remove_task(victim + TASK_AURA);
	if (g_KillFx && attacker >= 1 && attacker <= g_MaxPlayers && flag_get(g_IsPlasma, attacker) && victim != attacker)
		fx_kill(victim);
}

/* effects */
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

/* a glowing bolt from the gun to the impact point */
fx_tracer(id)
{
	zpru_fx_tracer(id, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
}

/* plasma bolt impact — sprite explosion + colored ring + splash damage */
fx_plasma_impact(id)
{
	if (!g_Sprite && !g_ExploSprite)
		return;

	/* traced end from the engine (where the bullet hit) */
	new impact_iv[3];
	get_user_origin(id, impact_iv, 3);

	new Float:impact[3], Float:start[3];
	IVecFVec(impact_iv, impact);
	new eye_iv[3];
	get_user_origin(id, eye_iv, 1);
	IVecFVec(eye_iv, start);
	new Float:dist = get_distance_f(start, impact);

	/* if traced end is on top of the player (self-hit), fall back to manual trace */
	if (dist < 32.0)
	{
		new Float:end[3], Float:dir[3];
		pev(id, pev_v_angle, dir);
		engfunc(EngFunc_MakeVectors, dir);
		global_get(glb_v_forward, dir);
		end[0] = start[0] + dir[0] * 8000.0;
		end[1] = start[1] + dir[1] * 8000.0;
		end[2] = start[2] + dir[2] * 8000.0;
		new tr = 0;
		engfunc(EngFunc_TraceLine, start, end, 0, id, tr);
		get_tr2(tr, TR_vecEndPos, impact);
		FVecIVec(impact, impact_iv);
		dist = get_distance_f(start, impact);
	}

	if (dist < 16.0 || dist > 4000.0)
		return;

	/* explosion sprite */
	if (g_ExploSprite)
	{
		message_begin(MSG_BROADCAST, SVC_TEMPENTITY);
		write_byte(TE_EXPLOSION);
		write_coord(impact_iv[0]);
		write_coord(impact_iv[1]);
		write_coord(impact_iv[2]);
		write_short(g_ExploSprite);
		write_byte(12);
		write_byte(12);
		write_byte(0);
		message_end();
	}

	/* colored plasma ring around the impact */
	if (g_Sprite)
		zpru_fx_ring(impact_iv, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2],
		             floatround(g_ExplodeRadius), 6, 12);

	/* small splash damage in radius */
	if (g_ExplodeDamage > 0)
	{
		for (new victim = 1; victim <= g_MaxPlayers; victim++)
		{
			if (!is_user_alive(victim) || !zp_core_is_zombie(victim)) continue;
			new Float:vorigin[3];
			pev(victim, pev_origin, vorigin);
			new Float:d = get_distance_f(impact, vorigin);
			if (d > g_ExplodeRadius) continue;
			new Float:power = 1.0 - (d / g_ExplodeRadius);
			if (power < 0.0) power = 0.0;
			ExecuteHamB(Ham_TakeDamage, victim, 0, id, float(g_ExplodeDamage) * power, DMG_BLAST);
		}
	}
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
		zpru_mode_notice("ZPRU_MODE_PLASMA_NOTICE", name, ZPRU_COLOR_HUMAN);
	}
}

/* test cmd */
yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_MODE_PLASMA_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_MODE_PLASMA_NO");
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
			console_print(id, "%L", id, "ZPRU_MODE_PLASMA_T_NOREG");
		else if (zp_gamemodes_get_current() != ZP_NO_GAME_MODE)
			console_print(id, "%L", id, "ZPRU_MODE_PLASMA_T_BUSY");
		else
		{
			console_print(id, "%L", id, "ZPRU_MODE_PLASMA_T_STARTING");
			zp_gamemodes_start(g_ModeId);
		}
		return PLUGIN_HANDLED;
	}

	new yn[24], i, heroes;
	for (i = 1; i <= g_MaxPlayers; i++)
		if (flag_get(g_IsPlasma, i))
			heroes++;

	console_print(id, "%L", id, "ZPRU_MODE_PLASMA_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_MODE_PLASMA_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_MODE_PLASMA_T_MODE", g_ZpName, g_ModeId, g_Chance, g_MinPlayers);
	console_print(id, "%L", id, "ZPRU_MODE_PLASMA_T_CURRENT", zp_gamemodes_get_current());
	yesno(id, bool:(g_Sprite != 0), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_MODE_PLASMA_T_SPRITE", g_SpriteName, yn);
	console_print(id, "%L", id, "ZPRU_MODE_PLASMA_T_LISTS", ArraySize(g_Models), ArraySize(g_Sounds));
	yesno(id, g_UnlimitedClip, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_MODE_PLASMA_T_WEAPON", g_WeaponName, g_WeaponId, yn);
	console_print(id, "%L", id, "ZPRU_MODE_PLASMA_T_HEROES", heroes);
	console_print(id, "%L", id, "ZPRU_MODE_PLASMA_T_HELP");
	return PLUGIN_HANDLED;
}