/*
 * ZPRU Kill Fade
 * A soft coloured screen flash (blue by default) for the human who kills a zombie; stronger on a headshot.
 * Optionally also for humans standing near the kill. A minimum gap between flashes keeps mass kills from
 * turning into a strobe. Nothing is drawn with files: it is a plain screen fade.
 * Config : configs/zpru_custom/killfade.json
 * Lang   : data/lang/zpru_custom/zpru_killfade.txt
 * Test   : zpru_test_killfade  (status) | zpru_test_killfade demo | zpru_test_killfade demo hs
 * Load order: after zpru_core and zp50_core.
 */
#include <amxmodx>
#include <amxmisc>
#include <zp50_core>
#include <zpru>

#define PLUGIN_ID	"killfade"

/* ---- config (defaults are used when killfade.json or a key is missing) ---- */
new bool:g_Killer = true, bool:g_Nearby = false;
new g_NearbyRadius = 600;
new Float:g_NearbyScale = 0.5;
new g_Alpha = 40, g_HeadshotAlpha = 70;
new Float:g_Fade = 0.5, Float:g_Hold = 0.1, Float:g_MinInterval = 0.4;
new g_Color[3];
new bool:g_CfgOk;

new g_MaxPlayers;
new Float:g_LastFlash[33];

public plugin_init()
{
	register_plugin("ZPRU Kill Fade", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);
	g_MaxPlayers = get_maxplayers();
	zpru_ui_color(ZPRU_COLOR_HUMAN, g_Color[0], g_Color[1], g_Color[2]);
	load_config();

	register_event("DeathMsg", "ev_death", "a");

	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_KILLFADE_LOG_NOCONF", "killfade.json");
		return;
	}
	g_CfgOk = true;
	zpru_cfg_bool(j, "killer", g_Killer);
	zpru_cfg_bool(j, "nearby", g_Nearby);
	zpru_cfg_int(j, "nearby_radius", g_NearbyRadius);
	zpru_cfg_float(j, "nearby_scale", g_NearbyScale);
	zpru_cfg_int(j, "alpha", g_Alpha);
	zpru_cfg_int(j, "headshot_alpha", g_HeadshotAlpha);
	zpru_cfg_float(j, "fade", g_Fade);
	zpru_cfg_float(j, "hold", g_Hold);
	zpru_cfg_float(j, "min_interval", g_MinInterval);

	new cname[16];
	zpru_cfg_str(j, "color", cname, charsmax(cname));
	zpru_color_by_name(cname, g_Color[0], g_Color[1], g_Color[2]);
	json_free(j);

	g_Alpha = clamp(g_Alpha, 0, 255);
	g_HeadshotAlpha = clamp(g_HeadshotAlpha, 0, 255);
	g_NearbyRadius = clamp(g_NearbyRadius, 50, 4000);
	g_NearbyScale = floatclamp(g_NearbyScale, 0.0, 1.0);
	g_Fade = floatclamp(g_Fade, 0.1, 5.0);
	g_Hold = floatclamp(g_Hold, 0.0, 3.0);
	if (g_MinInterval < 0.0)
		g_MinInterval = 0.0;
}

/* ------------------------------------------------------------------- logic */

/* one flash, unless this player already got one a moment ago */
flash(id, alpha)
{
	if (alpha < 1 || !is_user_connected(id) || is_user_bot(id))
		return;
	new Float:now = get_gametime();
	if (now - g_LastFlash[id] < g_MinInterval)
		return;
	g_LastFlash[id] = now;
	zpru_screen_flash(id, g_Color[0], g_Color[1], g_Color[2], alpha, g_Fade, g_Hold);
}

/* DeathMsg: 1 = killer, 2 = victim, 3 = headshot */
public ev_death()
{
	new killer = read_data(1), victim = read_data(2), headshot = read_data(3);
	if (killer < 1 || killer > g_MaxPlayers || victim < 1 || victim > g_MaxPlayers || killer == victim)
		return;
	if (!zp_core_is_zombie(victim) || zp_core_is_zombie(killer))
		return;

	new alpha = headshot ? g_HeadshotAlpha : g_Alpha;
	if (g_Killer)
		flash(killer, alpha);

	if (g_Nearby)
	{
		new vorigin[3], iorigin[3], id;
		get_user_origin(victim, vorigin);
		for (id = 1; id <= g_MaxPlayers; id++)
		{
			if (id == killer || !is_user_alive(id) || zp_core_is_zombie(id))
				continue;
			get_user_origin(id, iorigin);
			if (get_distance(vorigin, iorigin) <= g_NearbyRadius)
				flash(id, floatround(float(alpha) * g_NearbyScale));
		}
	}
}

public client_disconnected(id)
{
	g_LastFlash[id] = 0.0;
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_KILLFADE_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_KILLFADE_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new arg[8];
	read_argv(1, arg, charsmax(arg));

	/* a sample flash on the admin's own screen, to judge strength and colour */
	if (equali(arg, "demo") && id >= 1 && id <= g_MaxPlayers)
	{
		new arg2[8];
		read_argv(2, arg2, charsmax(arg2));
		g_LastFlash[id] = 0.0;
		flash(id, equali(arg2, "hs") ? g_HeadshotAlpha : g_Alpha);
		return PLUGIN_HANDLED;
	}

	new yn[24];
	console_print(id, "%L", id, "ZPRU_KILLFADE_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_KILLFADE_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_KILLFADE_T_WHO", g_Killer ? 1 : 0, g_Nearby ? 1 : 0, g_NearbyRadius, g_NearbyScale);
	console_print(id, "%L", id, "ZPRU_KILLFADE_T_LOOK", g_Alpha, g_HeadshotAlpha, g_Color[0], g_Color[1], g_Color[2]);
	console_print(id, "%L", id, "ZPRU_KILLFADE_T_TIMING", g_Fade, g_Hold, g_MinInterval);
	console_print(id, "%L", id, "ZPRU_KILLFADE_T_HELP");
	return PLUGIN_HANDLED;
}
