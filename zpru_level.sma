/*
 * ZPRU Level (XP, ranks, storage)
 * Players earn XP for killing the other side, for headshots, for ASSISTS (enough damage on a victim someone
 * else finished) and for infecting. XP becomes a level through a table in the config; every level has a rank
 * title in the language files. Progress is saved in an nvault database (by SteamID, or by name for players
 * without one) when a player leaves, when the map ends, and every few minutes.
 * This plugin ONLY counts and stores. Chat prefix, HUD, admin menu and level bonuses are separate plugins that
 * use zpru_level.inc. Players type /rank to see their own progress.
 * Config : configs/zpru_custom/level.json
 * Lang   : data/lang/zpru_custom/zpru_level.txt
 * Test   : zpru_test_level  (status) | zpru_test_level give   (adds XP to you to see a level-up)
 * Load order: after zpru_core and zp50_core; before plugins that use zpru_level.inc. Needs the nvault module.
 */
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <nvault>
#include <zp50_core>
#include <zpru_fx>
#include <zpru>
#include <zpru_level>

#define PLUGIN_ID	"level"
#define MAX_LEVELS	32
#define TASK_SAVE	100

/* the table used when level.json has none: the classic 19 ranks, each level needing twice the XP */
new const g_DefaultTable[] = { 0, 50, 100, 200, 400, 800, 1600, 3200, 6400, 12800, 25600, 51200, 102400, 204800, 409600, 819200, 1638400, 3276800, 6553600 };

/* ---- config (defaults are used when level.json or a key is missing) ---- */
new g_KillXp = 30, g_HeadshotXp = 60, g_AssistXp = 15, g_AssistMinDamage = 100, g_InfectXp = 25, g_ZombieKillXp = 15;
new Float:g_XpScale = 1.0, Float:g_Autosave = 120.0;
new g_MinPlayers = 2;
new bool:g_BotsEarn = false, bool:g_Announce = true;
new g_SayCmd[24] = "/rank";
new g_LevelSound[64] = "ambience/chimes.wav";
new g_Color[3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new g_XpTable[MAX_LEVELS], g_Levels;
new bool:g_CfgOk;

/* ---- state ---- */
new g_Vault = INVALID_HANDLE;
new g_Sprite, g_MaxPlayers;
new g_Xp[33], g_Level[33];
new bool:g_Loaded[33], bool:g_Dirty[33];
new g_Damage[33][33];
new g_FwdGain, g_FwdLevel;

public plugin_natives()
{
	register_library("zpru_level");
	register_native("zpru_level_get_xp", "native_get_xp");
	register_native("zpru_level_get_level", "native_get_level");
	register_native("zpru_level_get_max", "native_get_max");
	register_native("zpru_level_xp_for", "native_xp_for");
	register_native("zpru_level_add_xp", "native_add_xp");
	register_native("zpru_level_set_xp", "native_set_xp");
}

public plugin_precache()
{
	register_plugin("ZPRU Level", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);
	g_MaxPlayers = get_maxplayers();
	zpru_ui_color(ZPRU_COLOR_REWARD, g_Color[0], g_Color[1], g_Color[2]);

	load_config();

	if (g_SpriteName[0] && file_exists(g_SpriteName))
		g_Sprite = precache_model(g_SpriteName);
	if (g_LevelSound[0])
	{
		new path[96];
		formatex(path, charsmax(path), "sound/%s", g_LevelSound);
		if (file_exists(path))
			precache_sound(g_LevelSound);
		else
			g_LevelSound[0] = 0;
	}
}

public plugin_init()
{
	g_FwdGain = CreateMultiForward("zpru_fw_xp_gain", ET_IGNORE, FP_CELL, FP_CELL, FP_CELL);
	g_FwdLevel = CreateMultiForward("zpru_fw_level_up", ET_IGNORE, FP_CELL, FP_CELL);

	g_Vault = nvault_open("zpru_level");
	if (g_Vault == INVALID_HANDLE)
		log_amx("%L", LANG_SERVER, "ZPRU_LEVEL_LOG_NOVAULT");

	register_event("Damage", "ev_damage", "be", "2!0", "3=0", "4!0");
	register_event("DeathMsg", "ev_death", "a", "1>0");
	register_event("HLTV", "ev_new_round", "a", "1=0", "2=0");

	if (g_SayCmd[0])
	{
		new cmd[40];
		formatex(cmd, charsmax(cmd), "say %s", g_SayCmd);
		register_clcmd(cmd, "clcmd_rank");
		formatex(cmd, charsmax(cmd), "say_team %s", g_SayCmd);
		register_clcmd(cmd, "clcmd_rank");
	}
	register_clcmd("zpru_rank", "clcmd_rank");

	set_task(g_Autosave, "task_autosave", TASK_SAVE, _, _, "b");
	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

public plugin_end()
{
	new id;
	for (id = 1; id <= g_MaxPlayers; id++)
		save_player(id);
	if (g_Vault != INVALID_HANDLE)
		nvault_close(g_Vault);
}

load_config()
{
	g_Levels = sizeof g_DefaultTable;
	new i;
	for (i = 0; i < g_Levels; i++)
		g_XpTable[i] = g_DefaultTable[i];

	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_LEVEL_LOG_NOCONF", "level.json");
		return;
	}
	g_CfgOk = true;
	zpru_cfg_int(j, "kill_xp", g_KillXp);
	zpru_cfg_int(j, "headshot_xp", g_HeadshotXp);
	zpru_cfg_int(j, "assist_xp", g_AssistXp);
	zpru_cfg_int(j, "assist_min_damage", g_AssistMinDamage);
	zpru_cfg_int(j, "infect_xp", g_InfectXp);
	zpru_cfg_int(j, "zombie_kill_xp", g_ZombieKillXp);
	zpru_cfg_float(j, "xp_scale", g_XpScale);
	zpru_cfg_float(j, "autosave_seconds", g_Autosave);
	zpru_cfg_int(j, "min_players", g_MinPlayers);
	zpru_cfg_bool(j, "bots_earn", g_BotsEarn);
	zpru_cfg_bool(j, "announce_levelup", g_Announce);
	zpru_cfg_str(j, "say_command", g_SayCmd, charsmax(g_SayCmd));
	zpru_cfg_str(j, "levelup_sound", g_LevelSound, charsmax(g_LevelSound));
	zpru_cfg_str(j, "sprite", g_SpriteName, charsmax(g_SpriteName));

	new cname[16];
	zpru_cfg_str(j, "color", cname, charsmax(cname));
	zpru_color_by_name(cname, g_Color[0], g_Color[1], g_Color[2]);

	/* the level table: XP needed to reach level 0, 1, 2 ... (must start at 0 and only go up) */
	if (json_object_has_value(j, "xp_table", JSONArray))
	{
		new JSON:arr = json_object_get_value(j, "xp_table");
		new n = min(json_array_get_count(arr), MAX_LEVELS), prev = -1, v, count;
		for (i = 0; i < n; i++)
		{
			v = json_array_get_number(arr, i);
			if (v <= prev && i > 0)
				break;
			g_XpTable[i] = (i == 0) ? 0 : v;
			prev = g_XpTable[i];
			count++;
		}
		json_free(arr);
		if (count >= 2)
			g_Levels = count;
	}
	json_free(j);

	g_KillXp = max(g_KillXp, 0);
	g_HeadshotXp = max(g_HeadshotXp, 0);
	g_AssistXp = max(g_AssistXp, 0);
	g_AssistMinDamage = max(g_AssistMinDamage, 1);
	g_InfectXp = max(g_InfectXp, 0);
	g_ZombieKillXp = max(g_ZombieKillXp, 0);
	g_XpScale = floatclamp(g_XpScale, 0.0, 20.0);
	g_Autosave = floatclamp(g_Autosave, 30.0, 3600.0);
	g_MinPlayers = max(g_MinPlayers, 1);
}

/* ----------------------------------------------------------------- levels */

level_of(xp)
{
	new lv, i;
	for (i = 1; i < g_Levels; i++)
	{
		if (xp >= g_XpTable[i])
			lv = i;
	}
	return lv;
}

/* ---------------------------------------------------------------- storage */

/* the vault key: the SteamID, or the name for players who have none */
make_key(id, key[], len)
{
	new auth[40];
	get_user_authid(id, auth, charsmax(auth));
	if (!auth[0] || containi(auth, "LAN") != -1 || containi(auth, "PENDING") != -1 || containi(auth, "BOT") != -1 || containi(auth, "HLTV") != -1)
	{
		new name[32];
		get_user_name(id, name, charsmax(name));
		formatex(key, len, "N_%s", name);
	}
	else
		copy(key, len, auth);
}

public client_putinserver(id)
{
	g_Xp[id] = 0;
	g_Level[id] = 0;
	g_Dirty[id] = false;
	g_Loaded[id] = false;
	arrayset(g_Damage[id], 0, 33);

	if (is_user_bot(id) || is_user_hltv(id))
	{
		/* bots earn only in memory, and only if the config says so */
		g_Loaded[id] = g_BotsEarn;
		return;
	}
	if (g_Vault != INVALID_HANDLE)
	{
		new key[64];
		make_key(id, key, charsmax(key));
		g_Xp[id] = nvault_get(g_Vault, key);
	}
	g_Level[id] = level_of(g_Xp[id]);
	g_Loaded[id] = true;
}

save_player(id)
{
	if (id < 1 || id > g_MaxPlayers || !g_Loaded[id] || !g_Dirty[id] || g_Vault == INVALID_HANDLE || is_user_bot(id))
		return;
	new key[64], val[16];
	make_key(id, key, charsmax(key));
	num_to_str(g_Xp[id], val, charsmax(val));
	nvault_set(g_Vault, key, val);
	g_Dirty[id] = false;
}

public client_disconnected(id)
{
	save_player(id);
	g_Loaded[id] = false;
	g_Xp[id] = 0;
	g_Level[id] = 0;
	arrayset(g_Damage[id], 0, 33);
	new k;
	for (k = 1; k <= g_MaxPlayers; k++)
		g_Damage[k][id] = 0;
}

/* only players whose data changed are written */
public task_autosave()
{
	new id;
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (is_user_connected(id))
			save_player(id);
	}
}

/* ------------------------------------------------------------------ XP */

/* the one place where XP changes. amount is already final here. Returns the new total or -1. */
give_xp(id, amount, bool:silent)
{
	if (id < 1 || id > g_MaxPlayers || !g_Loaded[id] || !is_user_connected(id))
		return -1;

	new old = g_Level[id];
	g_Xp[id] = max(g_Xp[id] + amount, 0);
	g_Level[id] = level_of(g_Xp[id]);
	g_Dirty[id] = true;

	new ret;
	if (amount > 0)
		ExecuteForward(g_FwdGain, ret, id, amount, g_Xp[id]);

	if (g_Level[id] > old)
	{
		new lv;
		for (lv = old + 1; lv <= g_Level[id]; lv++)
		{
			ExecuteForward(g_FwdLevel, ret, id, lv);
			if (!silent && g_Announce)
				announce(id, lv);
		}
	}
	return g_Xp[id];
}

/* XP from the game's own rules: scaled by xp_scale, and only with enough players */
award(id, base)
{
	if (base < 1 || zpru_alive_count() < g_MinPlayers)
		return;
	new amount = floatround(float(base) * g_XpScale);
	if (amount >= 1)
		give_xp(id, amount, false);
}

announce(id, level)
{
	new rank[48];
	zpru_level_rank_name(id, level, rank, charsmax(rank));

	zpru_hud_set(ZPRU_ZONE_SUMMARY, ZPRU_COLOR_REWARD, 4.0, 1);
	show_hudmessage(id, "%L", id, "ZPRU_LEVEL_UP", rank, level + 1);
	client_print(id, print_chat, "%L", id, "ZPRU_LEVEL_UP_CHAT", rank, level + 1);

	if (is_user_alive(id))
	{
		new origin[3];
		get_user_origin(id, origin);
		origin[2] -= 30;
		zpru_fx_ring(origin, g_Sprite, g_Color[0], g_Color[1], g_Color[2], 90, 7, 14, 200);
		origin[2] += 30;
		zpru_fx_flash(origin, g_Color[0], g_Color[1], g_Color[2], 35, 8, 20);
		if (g_LevelSound[0])
			emit_sound(id, CHAN_STATIC, g_LevelSound, 0.8, ATTN_NORM, 0, PITCH_NORM);
	}
}

/* ------------------------------------------------------------- earning it */

/* damage dealt to the other side, remembered per attacker and victim until the victim dies */
public ev_damage(victim)
{
	new attacker = get_user_attacker(victim);
	if (attacker < 1 || attacker > g_MaxPlayers || attacker == victim)
		return;
	g_Damage[attacker][victim] += read_data(2);
}

/* DeathMsg: 1 = killer, 2 = victim, 3 = headshot */
public ev_death()
{
	new killer = read_data(1), victim = read_data(2), headshot = read_data(3);
	if (victim < 1 || victim > g_MaxPlayers)
		return;

	new victim_zombie = zp_core_is_zombie(victim) ? 1 : 0;
	new a;
	if (killer >= 1 && killer <= g_MaxPlayers && killer != victim && (zp_core_is_zombie(killer) ? 1 : 0) != victim_zombie)
	{
		if (victim_zombie)
			award(killer, headshot ? g_HeadshotXp : g_KillXp);
		else
			award(killer, g_ZombieKillXp);

		/* assists: everybody else on the killer's side who did enough damage to the victim */
		for (a = 1; a <= g_MaxPlayers; a++)
		{
			if (a == killer || !is_user_connected(a) || g_Damage[a][victim] < g_AssistMinDamage)
				continue;
			if ((zp_core_is_zombie(a) ? 1 : 0) == victim_zombie)
				continue;
			award(a, g_AssistXp);
		}
	}

	for (a = 1; a <= g_MaxPlayers; a++)
		g_Damage[a][victim] = 0;
}

public zp_fw_core_infect_post(id, attacker)
{
	if (attacker >= 1 && attacker <= g_MaxPlayers && attacker != id)
		award(attacker, g_InfectXp);
}

public ev_new_round()
{
	new a;
	for (a = 1; a <= g_MaxPlayers; a++)
		arrayset(g_Damage[a], 0, 33);
}

/* ----------------------------------------------------------------- natives */

public native_get_xp(plugin, params)
{
	new id = get_param(1);
	return (id >= 1 && id <= g_MaxPlayers && g_Loaded[id]) ? g_Xp[id] : 0;
}

public native_get_level(plugin, params)
{
	new id = get_param(1);
	return (id >= 1 && id <= g_MaxPlayers && g_Loaded[id]) ? g_Level[id] : 0;
}

public native_get_max(plugin, params)
{
	return g_Levels - 1;
}

public native_xp_for(plugin, params)
{
	new level = get_param(1);
	return (level >= 0 && level < g_Levels) ? g_XpTable[level] : -1;
}

public native_add_xp(plugin, params)
{
	return give_xp(get_param(1), get_param(2), bool:get_param(3));
}

public native_set_xp(plugin, params)
{
	new id = get_param(1);
	if (id < 1 || id > g_MaxPlayers || !g_Loaded[id])
		return -1;
	g_Xp[id] = max(get_param(2), 0);
	g_Level[id] = level_of(g_Xp[id]);
	g_Dirty[id] = true;
	return g_Xp[id];
}

/* ---------------------------------------------------------------- /rank */

public clcmd_rank(id)
{
	if (!is_user_connected(id))
		return PLUGIN_HANDLED;
	if (!g_Loaded[id])
	{
		client_print(id, print_chat, "%L", id, "ZPRU_LEVEL_NOT_LOADED");
		return PLUGIN_HANDLED;
	}

	new rank[48], lv = g_Level[id];
	zpru_level_rank_name(id, lv, rank, charsmax(rank));
	if (lv >= g_Levels - 1)
		client_print(id, print_chat, "%L", id, "ZPRU_LEVEL_STATS_MAX", rank, lv + 1, g_Xp[id]);
	else
		client_print(id, print_chat, "%L", id, "ZPRU_LEVEL_STATS", rank, lv + 1, g_Xp[id], g_XpTable[lv + 1] - g_Xp[id]);
	return PLUGIN_HANDLED;
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_LEVEL_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_LEVEL_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new arg[8];
	read_argv(1, arg, charsmax(arg));

	/* 100 XP for the admin, to see the level-up show and check that saving works */
	if (equali(arg, "give") && id >= 1 && id <= g_MaxPlayers)
	{
		give_xp(id, 100, false);
		return PLUGIN_HANDLED;
	}

	new yn[24], rank[48];
	console_print(id, "%L", id, "ZPRU_LEVEL_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_LEVEL_T_JSON", yn);
	yesno(id, bool:(g_Vault != INVALID_HANDLE), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_LEVEL_T_VAULT", yn);
	console_print(id, "%L", id, "ZPRU_LEVEL_T_XP", g_KillXp, g_HeadshotXp, g_AssistXp, g_AssistMinDamage, g_InfectXp, g_ZombieKillXp);
	console_print(id, "%L", id, "ZPRU_LEVEL_T_RULES", g_XpScale, g_MinPlayers, g_BotsEarn ? 1 : 0, g_Autosave);
	console_print(id, "%L", id, "ZPRU_LEVEL_T_TABLE", g_Levels, g_XpTable[g_Levels - 1]);
	if (id >= 1 && id <= g_MaxPlayers && g_Loaded[id])
	{
		zpru_level_rank_name(id, g_Level[id], rank, charsmax(rank));
		console_print(id, "%L", id, "ZPRU_LEVEL_T_YOU", rank, g_Level[id] + 1, g_Xp[id]);
	}
	console_print(id, "%L", id, "ZPRU_LEVEL_T_HELP", g_SayCmd);
	return PLUGIN_HANDLED;
}
