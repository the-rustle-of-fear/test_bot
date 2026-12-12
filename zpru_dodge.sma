/*
 * ZPRU Dodge
 * Double-tap a movement key (W by default) to dash that way. One dash, then a cooldown (set in the config).
 * Works for humans by default; zombies and the sideways/backward keys are switches in the config.
 * The dash leaves a short trail and a ring on the floor, both drawn by code (one stock sprite, optional).
 * Config : configs/zpru_custom/dodge.json
 * Lang   : data/lang/zpru_custom/zpru_dodge.txt
 * Test   : zpru_test_dodge  (status) | zpru_test_dodge go   (dash forward now, ignoring the cooldown)
 * Load order: after zpru_core and zp50_core.
 */
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <zp50_core>
#include <zpru_fx>
#include <zpru>

#define PLUGIN_ID	"dodge"
#define TASK_READY	100

/* the four dash directions: key bit and the yaw turn from the view direction */
const DIRS = 4;
new const g_KeyBit[DIRS] = { IN_FORWARD, IN_BACK, IN_MOVELEFT, IN_MOVERIGHT };
new const Float:g_Turn[DIRS] = { 0.0, 180.0, 90.0, -90.0 };

/* cosmetic timing only (not balance): how often "dodge is on cooldown" may be shown */
const Float:HINT_GAP = 1.0;

/* ---- config (defaults are used when dodge.json or a key is missing) ---- */
new bool:g_Humans = true, bool:g_Zombies = false;
new bool:g_DirOn[DIRS] = { true, false, false, false };
new Float:g_TapWindow = 0.25, Float:g_Force = 550.0, Float:g_Lift = 120.0, Float:g_Cooldown = 4.0;
new bool:g_GroundOnly = true, bool:g_Hud = true, bool:g_Trail = true;
new g_Sound[64];
new g_Color[3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new bool:g_CfgOk;

/* ---- state ---- */
new g_Sprite, g_MaxPlayers;
new Float:g_LastTap[33][DIRS], Float:g_Next[33], Float:g_LastHint[33];

public plugin_precache()
{
	register_plugin("ZPRU Dodge", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);
	g_MaxPlayers = get_maxplayers();
	zpru_ui_color(ZPRU_COLOR_HUMAN, g_Color[0], g_Color[1], g_Color[2]);

	load_config();

	if (g_SpriteName[0] && file_exists(g_SpriteName))
		g_Sprite = precache_model(g_SpriteName);
	if (g_Sound[0])
	{
		new path[80];
		formatex(path, charsmax(path), "sound/%s", g_Sound);
		if (file_exists(path))
			precache_sound(g_Sound);
		else
			g_Sound[0] = 0;
	}
}

public plugin_init()
{
	register_forward(FM_PlayerPreThink, "fw_PreThink");
	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_DODGE_LOG_NOCONF", "dodge.json");
		return;
	}
	g_CfgOk = true;
	zpru_cfg_bool(j, "humans", g_Humans);
	zpru_cfg_bool(j, "zombies", g_Zombies);
	zpru_cfg_bool(j, "forward", g_DirOn[0]);
	zpru_cfg_bool(j, "back", g_DirOn[1]);
	zpru_cfg_bool(j, "left", g_DirOn[2]);
	zpru_cfg_bool(j, "right", g_DirOn[3]);
	zpru_cfg_float(j, "tap_window", g_TapWindow);
	zpru_cfg_float(j, "force", g_Force);
	zpru_cfg_float(j, "lift", g_Lift);
	zpru_cfg_float(j, "cooldown", g_Cooldown);
	zpru_cfg_bool(j, "ground_only", g_GroundOnly);
	zpru_cfg_bool(j, "hud", g_Hud);
	zpru_cfg_bool(j, "trail", g_Trail);
	zpru_cfg_str(j, "sound", g_Sound, charsmax(g_Sound));
	zpru_cfg_str(j, "sprite", g_SpriteName, charsmax(g_SpriteName));

	new cname[16];
	zpru_cfg_str(j, "color", cname, charsmax(cname));
	zpru_color_by_name(cname, g_Color[0], g_Color[1], g_Color[2]);
	json_free(j);

	g_TapWindow = floatclamp(g_TapWindow, 0.1, 1.0);
	g_Force = floatclamp(g_Force, 100.0, 2000.0);
	g_Lift = floatclamp(g_Lift, 0.0, 600.0);
	if (g_Cooldown < 0.0)
		g_Cooldown = 0.0;
}

/* ------------------------------------------------------------------- input */

/* who may dodge */
bool:may_dodge(id)
{
	if (!is_user_alive(id) || (pev(id, pev_flags) & FL_FROZEN))
		return false;
	return zp_core_is_zombie(id) ? g_Zombies : g_Humans;
}

public fw_PreThink(id)
{
	if (!is_user_alive(id))
		return FMRES_IGNORED;

	new buttons = pev(id, pev_button);
	new pressed = buttons & ~pev(id, pev_oldbuttons);
	if (!pressed)
		return FMRES_IGNORED;

	new k;
	for (k = 0; k < DIRS; k++)
	{
		if (!g_DirOn[k] || !(pressed & g_KeyBit[k]))
			continue;
		if (!may_dodge(id))
			return FMRES_IGNORED;

		/* second press inside the window = dash; the tap time is cleared so a third press starts over */
		new Float:now = get_gametime();
		if (now - g_LastTap[id][k] <= g_TapWindow)
		{
			g_LastTap[id][k] = 0.0;
			try_dash(id, k);
		}
		else
			g_LastTap[id][k] = now;
	}
	return FMRES_IGNORED;
}

/* ------------------------------------------------------------------- dash */

try_dash(id, dir)
{
	new Float:now = get_gametime();
	if (now < g_Next[id])
	{
		/* too early: tell him how long, but not on every double-tap */
		if (g_Hud && now - g_LastHint[id] > HINT_GAP)
		{
			g_LastHint[id] = now;
			zpru_hud_set(ZPRU_ZONE_RIGHT_MIDDLE, ZPRU_COLOR_HUMAN, 1.0);
			show_hudmessage(id, "%L", id, "ZPRU_DODGE_WAIT", floatround(g_Next[id] - now, floatround_ceil));
		}
		return;
	}
	if (g_GroundOnly && !(pev(id, pev_flags) & FL_ONGROUND))
		return;

	do_dash(id, dir);
	g_Next[id] = now + g_Cooldown;

	remove_task(id + TASK_READY);
	if (g_Hud && g_Cooldown > 0.0)
		set_task(g_Cooldown, "task_ready", id + TASK_READY);
}

/* the dash itself (also used by the test command, which ignores the cooldown) */
do_dash(id, dir)
{
	new Float:ang[3], Float:fwd[3], Float:vel[3];
	pev(id, pev_v_angle, ang);
	ang[0] = 0.0;
	ang[1] += g_Turn[dir];
	angle_vector(ang, ANGLEVECTOR_FORWARD, fwd);
	vel[0] = fwd[0] * g_Force;
	vel[1] = fwd[1] * g_Force;
	vel[2] = g_Lift;
	set_pev(id, pev_velocity, vel);

	new origin[3];
	get_user_origin(id, origin);
	origin[2] -= 30;
	zpru_fx_ring(origin, g_Sprite, g_Color[0], g_Color[1], g_Color[2], 70, 4, 8, 160);
	if (g_Trail)
		zpru_fx_trail(id, g_Sprite, g_Color[0], g_Color[1], g_Color[2], 4, 6, 160);
	if (g_Sound[0])
		emit_sound(id, CHAN_STATIC, g_Sound, 1.0, ATTN_NORM, 0, PITCH_NORM);
}

/* a short "ready" note when the cooldown is over */
public task_ready(taskid)
{
	new id = taskid - TASK_READY;
	if (!may_dodge(id))
		return;
	zpru_hud_set(ZPRU_ZONE_RIGHT_MIDDLE, ZPRU_COLOR_HUMAN, 1.0);
	show_hudmessage(id, "%L", id, "ZPRU_DODGE_READY");
}

public client_disconnected(id)
{
	remove_task(id + TASK_READY);
	g_Next[id] = 0.0;
	g_LastHint[id] = 0.0;
	arrayset(_:g_LastTap[id], 0, DIRS);
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_DODGE_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_DODGE_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new arg[8];
	read_argv(1, arg, charsmax(arg));

	/* dash forward right now, whatever the team, key or cooldown, to feel the force */
	if (equali(arg, "go") && id >= 1 && id <= g_MaxPlayers && is_user_alive(id))
	{
		do_dash(id, 0);
		return PLUGIN_HANDLED;
	}

	new yn[24];
	console_print(id, "%L", id, "ZPRU_DODGE_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_DODGE_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_DODGE_T_WHO", g_Humans ? 1 : 0, g_Zombies ? 1 : 0);
	console_print(id, "%L", id, "ZPRU_DODGE_T_KEYS", g_DirOn[0] ? 1 : 0, g_DirOn[1] ? 1 : 0, g_DirOn[2] ? 1 : 0, g_DirOn[3] ? 1 : 0);
	console_print(id, "%L", id, "ZPRU_DODGE_T_FORCE", g_Force, g_Lift, g_Cooldown, g_TapWindow);
	yesno(id, bool:(g_Sprite != 0), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_DODGE_T_FX", g_SpriteName, yn);
	console_print(id, "%L", id, "ZPRU_DODGE_T_HELP");
	return PLUGIN_HANDLED;
}
