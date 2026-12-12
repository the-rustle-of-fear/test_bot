/*
 * ZPRU Infection Method: "rise from the dead"
 * In rounds where ZP allows infection, a zombie's bite no longer converts a human on the spot. Zombies hurt
 * humans normally; when a human DIES he rises as a zombie after a short delay, at the place where he fell.
 * While he waits, a faint ring marks the spot (a warning for the living) and the dead player sees a
 * countdown; when he rises there is a ring, a flash and a camera shake. The last human never rises (the
 * round ends), and rounds in which a mode already forbids infection (the boss modes) are left alone.
 * Config : configs/zpru_custom/infect_method.json
 * Lang   : data/lang/zpru_custom/zpru_infect_method.txt
 * Test   : zpru_test_infect_method  (status) | zpru_test_infect_method demo   (shows the rising effect on you)
 * Load order: after zpru_core, zp50_core and zp50_gamemodes.
 */
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <hamsandwich>
#include <cs_ham_bots_api>
#include <zp50_core>
#include <zp50_gamemodes>
#include <zpru_fx>
#include <zpru_move>
#include <zpru>

#define PLUGIN_ID	"infect_method"
#define TASK_RISE	100
#define TASK_COUNT	200
#define TASK_PLACE	300
#define TASK_DETECT	400

/* cosmetic timings only (not balance) */
const Float:DETECT_DELAY = 0.3;
const Float:COUNT_INTERVAL = 1.0;
const Float:PLACE_DELAY = 0.1;

/* ---- config (defaults are used when infect_method.json or a key is missing) ---- */
new Float:g_RiseDelay = 5.0;
new bool:g_OnlyZombieKills = false, bool:g_AtDeathSpot = true, bool:g_ShowCountdown = true, bool:g_Marker = true;
new g_Color[3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new bool:g_CfgOk;
new Array:g_Modes;

/* ---- state ---- */
new g_Sprite, g_MaxPlayers;
new bool:g_Active, bool:g_Changed;
new g_Waiting, g_Pending;
new Float:g_Spot[33][3], Float:g_RiseAt[33];

public plugin_precache()
{
	register_plugin("ZPRU Infection Method", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);
	g_MaxPlayers = get_maxplayers();
	g_Modes = ArrayCreate(32);
	zpru_ui_color(ZPRU_COLOR_ZOMBIE, g_Color[0], g_Color[1], g_Color[2]);

	load_config();
	if (g_SpriteName[0] && file_exists(g_SpriteName))
		g_Sprite = precache_model(g_SpriteName);
}

public plugin_init()
{
	RegisterHam(Ham_Killed, "player", "fw_Killed");
	RegisterHamBots(Ham_Killed, "fw_Killed");
	RegisterHam(Ham_Killed, "player", "fw_Killed_Post", 1);
	RegisterHamBots(Ham_Killed, "fw_Killed_Post", 1);
	register_event("HLTV", "ev_new_round", "a", "1=0", "2=0");

	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_INFECT_METHOD_LOG_NOCONF", "infect_method.json");
		return;
	}
	g_CfgOk = true;
	zpru_cfg_float(j, "respawn_delay", g_RiseDelay);
	zpru_cfg_bool(j, "only_zombie_kills", g_OnlyZombieKills);
	zpru_cfg_bool(j, "at_death_spot", g_AtDeathSpot);
	zpru_cfg_bool(j, "show_countdown", g_ShowCountdown);
	zpru_cfg_bool(j, "marker", g_Marker);
	zpru_cfg_list(j, "only_modes", g_Modes);
	zpru_cfg_str(j, "sprite", g_SpriteName, charsmax(g_SpriteName));

	new cname[16];
	zpru_cfg_str(j, "color", cname, charsmax(cname));
	zpru_color_by_name(cname, g_Color[0], g_Color[1], g_Color[2]);
	json_free(j);

	g_RiseDelay = floatclamp(g_RiseDelay, 1.0, 60.0);
}

/* -------------------------------------------------------- which rounds count */

/* a mode may set "no infection" in its own start forward, so the check is made a moment later */
public zp_fw_gamemodes_start(game_mode_id)
{
	g_Active = false;
	g_Changed = false;
	remove_task(TASK_DETECT);
	set_task(DETECT_DELAY, "task_detect", TASK_DETECT);
}

public task_detect()
{
	if (!zp_gamemodes_get_allow_infect() || !mode_allowed())
		return;

	/* an infection round: bites now only hurt, deaths rise instead */
	zp_gamemodes_set_allow_infect(false);
	g_Active = true;
	g_Changed = true;
}

/* with only_modes empty every infection round counts; otherwise only the listed ZP mode names */
bool:mode_allowed()
{
	new n = ArraySize(g_Modes);
	if (!n)
		return true;

	new current = zp_gamemodes_get_current();
	new cur[32], name[32], i;
	zp_gamemodes_get_name(current, cur, charsmax(cur));
	for (i = 0; i < n; i++)
	{
		ArrayGetString(g_Modes, i, name, charsmax(name));
		if (equali(cur, name))
			return true;
	}
	return false;
}

public zp_fw_gamemodes_end(game_mode_id)
{
	if (g_Changed)
		zp_gamemodes_set_allow_infect(true);
	g_Active = false;
	g_Changed = false;
	cancel_all();
}

/* ------------------------------------------------------------------ deaths */

/* where he fell (taken before the body is moved) */
public fw_Killed(victim, attacker, shouldgib)
{
	if (g_Active && !zp_core_is_zombie(victim))
		pev(victim, pev_origin, g_Spot[victim]);
}

public fw_Killed_Post(victim, attacker, shouldgib)
{
	if (!g_Active || zp_core_is_zombie(victim) || zp_core_is_last_human(victim))
		return;
	if (g_OnlyZombieKills && (attacker < 1 || attacker > g_MaxPlayers || !is_user_connected(attacker) || !zp_core_is_zombie(attacker)))
		return;

	g_Waiting |= (1 << (victim & 31));
	g_RiseAt[victim] = get_gametime() + g_RiseDelay;

	remove_task(victim + TASK_RISE);
	set_task(g_RiseDelay, "task_rise", victim + TASK_RISE);
	remove_task(victim + TASK_COUNT);
	set_task(COUNT_INTERVAL, "task_count", victim + TASK_COUNT, _, _, "b");
}

/* once a second while he waits: his countdown, and a faint ring on the spot for everybody */
public task_count(taskid)
{
	new id = taskid - TASK_COUNT;
	if (!(g_Waiting & (1 << (id & 31))) || !is_user_connected(id))
	{
		remove_task(taskid);
		return;
	}

	if (g_ShowCountdown && !is_user_bot(id))
	{
		zpru_hud_set(ZPRU_ZONE_TOP_CENTRE, ZPRU_COLOR_ZOMBIE, 1.2);
		show_hudmessage(id, "%L", id, "ZPRU_INFECT_METHOD_H_COUNT", floatround(g_RiseAt[id] - get_gametime(), floatround_ceil));
	}
	if (g_Marker)
	{
		new origin[3];
		FVecIVec(g_Spot[id], origin);
		origin[2] -= 30;
		zpru_fx_ring(origin, g_Sprite, g_Color[0], g_Color[1], g_Color[2], 35, 8, 5, 110);
	}
}

/* time is up: he comes back as a zombie (ZP does the respawn and the infection) */
public task_rise(taskid)
{
	new id = taskid - TASK_RISE;
	remove_task(id + TASK_COUNT);
	g_Waiting &= ~(1 << (id & 31));

	if (!g_Active || !is_user_connected(id) || is_user_alive(id) || zp_core_get_human_count() < 1)
		return;

	g_Pending |= (1 << (id & 31));
	zp_core_respawn_as_zombie(id, true);
}

/* the respawn has finished: put him on the spot where he fell */
public zp_fw_core_infect_post(id, attacker)
{
	if (!(g_Pending & (1 << (id & 31))))
		return;
	g_Pending &= ~(1 << (id & 31));
	remove_task(id + TASK_PLACE);
	set_task(PLACE_DELAY, "task_place", id + TASK_PLACE);
}

public task_place(taskid)
{
	new id = taskid - TASK_PLACE;
	if (!is_user_alive(id))
		return;

	if (g_AtDeathSpot)
	{
		/* a little above the floor; if that spot is blocked he keeps the normal spawn point */
		new Float:spot[3];
		spot[0] = g_Spot[id][0];
		spot[1] = g_Spot[id][1];
		spot[2] = g_Spot[id][2] + 6.0;
		if (!zpru_move_is_stuck(id, spot))
		{
			engfunc(EngFunc_SetOrigin, id, spot);
			set_pev(id, pev_velocity, Float:{0.0, 0.0, 0.0});
		}
	}

	new origin[3];
	get_user_origin(id, origin);
	rise_effect(origin, id);
}

/* a ring, a flash, sparks, and a shake for everybody close */
rise_effect(const origin[3], who)
{
	new feet[3];
	feet[0] = origin[0];
	feet[1] = origin[1];
	feet[2] = origin[2] - 30;
	zpru_fx_ring(feet, g_Sprite, g_Color[0], g_Color[1], g_Color[2], 120, 7, 16, 200);
	zpru_fx_ring(feet, g_Sprite, g_Color[0], g_Color[1], g_Color[2], 60, 5, 10, 200);
	zpru_fx_flash(origin, g_Color[0], g_Color[1], g_Color[2], 40, 10, 15);
	zpru_fx_sparks(origin);

	new id, io[3], dx, dy;
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_alive(id) || is_user_bot(id))
			continue;
		get_user_origin(id, io);
		dx = io[0] - origin[0];
		dy = io[1] - origin[1];
		if (id == who || dx * dx + dy * dy < 300 * 300)
			zpru_fx_shake(id, 5.0, 0.6, 4.0);
	}
}

/* ------------------------------------------------------------------ cleanup */

cancel_all()
{
	new id;
	for (id = 1; id <= g_MaxPlayers; id++)
		cancel(id);
}

cancel(id)
{
	remove_task(id + TASK_RISE);
	remove_task(id + TASK_COUNT);
	remove_task(id + TASK_PLACE);
	g_Waiting &= ~(1 << (id & 31));
	g_Pending &= ~(1 << (id & 31));
}

public ev_new_round()
{
	g_Active = false;
	g_Changed = false;
	remove_task(TASK_DETECT);
	cancel_all();
}

public client_disconnected(id)
{
	cancel(id);
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_INFECT_METHOD_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_INFECT_METHOD_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new arg[8];
	read_argv(1, arg, charsmax(arg));

	/* the rising effect on the admin himself, to judge the look */
	if (equali(arg, "demo") && id >= 1 && id <= g_MaxPlayers && is_user_alive(id))
	{
		new origin[3];
		get_user_origin(id, origin);
		rise_effect(origin, id);
		return PLUGIN_HANDLED;
	}

	new yn[24], i, waiting;
	for (i = 1; i <= g_MaxPlayers; i++)
	{
		if (g_Waiting & (1 << (i & 31)))
			waiting++;
	}

	console_print(id, "%L", id, "ZPRU_INFECT_METHOD_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_INFECT_METHOD_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_INFECT_METHOD_T_RULES", g_RiseDelay, g_OnlyZombieKills ? 1 : 0, g_AtDeathSpot ? 1 : 0);
	console_print(id, "%L", id, "ZPRU_INFECT_METHOD_T_MODES", ArraySize(g_Modes));
	yesno(id, g_Active, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_INFECT_METHOD_T_NOW", yn, waiting);
	yesno(id, bool:(g_Sprite != 0), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_INFECT_METHOD_T_FX", g_SpriteName, yn);
	console_print(id, "%L", id, "ZPRU_INFECT_METHOD_T_HELP");
	return PLUGIN_HANDLED;
}
