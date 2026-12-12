/*
 * ZPRU Round Leaders
 * Counts, for every round, who killed the most enemies, who infected the most humans and who did the most
 * damage, and shows the leaders to everybody when the round ends (HUD summary zone, each player in his own
 * language). Other plugins can react to the result through the forward
 *     public zpru_fw_round_leaders(killer, infector, damager)     // player ids, 0 = nobody
 * Config : configs/zpru_custom/leaders.json
 * Lang   : data/lang/zpru_custom/zpru_leaders.txt
 * Test   : zpru_test_leaders  (status) | zpru_test_leaders show   (shows the current leaders to you)
 * Load order: after zpru_core and zp50_core.
 */
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <hamsandwich>
#include <cs_ham_bots_api>
#include <zp50_core>
#include <zpru>

#define PLUGIN_ID	"leaders"
#define MAX_LIST	3

/* ---- config (defaults are used when leaders.json or a key is missing) ---- */
new g_ListSize = 1;
new Float:g_Hold = 8.0;
new g_CompactAbove = 1000;
new bool:g_UseKills = true, bool:g_UseInfections = true, bool:g_UseDamage = true;
new ZpruColor:g_Color = ZPRU_COLOR_REWARD;
new bool:g_CfgOk;

/* ---- state (reset every round) ---- */
new g_Kills[33], g_Infect[33], g_Damage[33], g_HpBefore[33];
new g_MaxPlayers, g_Fwd;
new bool:g_Shown;

public plugin_init()
{
	register_plugin("ZPRU Round Leaders", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);
	load_config();
	g_MaxPlayers = get_maxplayers();
	g_Fwd = CreateMultiForward("zpru_fw_round_leaders", ET_IGNORE, FP_CELL, FP_CELL, FP_CELL);

	RegisterHam(Ham_Killed, "player", "fw_Killed_Post", 1);
	RegisterHamBots(Ham_Killed, "fw_Killed_Post", 1);
	RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage_Pre");
	RegisterHamBots(Ham_TakeDamage, "fw_TakeDamage_Pre");
	RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage_Post", 1);
	RegisterHamBots(Ham_TakeDamage, "fw_TakeDamage_Post", 1);

	register_event("HLTV", "ev_new_round", "a", "1=0", "2=0");
	register_logevent("ev_round_end", 2, "1=Round_End");

	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_LEADERS_LOG_NOCONF", "leaders.json");
		return;
	}
	g_CfgOk = true;
	zpru_cfg_int(j, "list_size", g_ListSize);
	zpru_cfg_float(j, "hold", g_Hold);
	zpru_cfg_int(j, "compact_above", g_CompactAbove);
	zpru_cfg_bool(j, "kills", g_UseKills);
	zpru_cfg_bool(j, "infections", g_UseInfections);
	zpru_cfg_bool(j, "damage", g_UseDamage);

	new cname[16];
	zpru_cfg_str(j, "color", cname, charsmax(cname));
	g_Color = zpru_color_index(cname, g_Color);
	json_free(j);

	g_ListSize = clamp(g_ListSize, 1, MAX_LIST);
	if (g_Hold < 2.0)
		g_Hold = 2.0;
	g_CompactAbove = max(g_CompactAbove, 100);
}

/* ---------------------------------------------------------------- counting */

public ev_new_round()
{
	g_Shown = false;
	arrayset(g_Kills, 0, sizeof g_Kills);
	arrayset(g_Infect, 0, sizeof g_Infect);
	arrayset(g_Damage, 0, sizeof g_Damage);
}

/* a kill counts only against the other side (human <-> zombie); infections are counted separately */
public fw_Killed_Post(victim, attacker, shouldgib)
{
	if (!g_UseKills || attacker < 1 || attacker > g_MaxPlayers || victim == attacker || !is_user_connected(attacker))
		return;
	if (zp_core_is_zombie(victim) == zp_core_is_zombie(attacker))
		return;
	g_Kills[attacker]++;
}

public zp_fw_core_infect_post(id, attacker)
{
	if (!g_UseInfections || attacker < 1 || attacker > g_MaxPlayers || attacker == id)
		return;
	g_Infect[attacker]++;
}

/* the damage that really went through = health before minus health after */
public fw_TakeDamage_Pre(victim, inflictor, attacker, Float:damage, damagebits)
{
	if (!g_UseDamage)
		return;
	new Float:hp;
	pev(victim, pev_health, hp);
	g_HpBefore[victim] = floatround(hp);
}

public fw_TakeDamage_Post(victim, inflictor, attacker, Float:damage, damagebits)
{
	if (!g_UseDamage || attacker < 1 || attacker > g_MaxPlayers || victim == attacker || !is_user_connected(attacker))
		return;
	if (zp_core_is_zombie(victim) == zp_core_is_zombie(attacker))
		return;
	new Float:hp;
	pev(victim, pev_health, hp);
	new dealt = g_HpBefore[victim] - floatround(hp);
	if (dealt > 0)
		g_Damage[attacker] += dealt;
}

public client_disconnected(id)
{
	g_Kills[id] = 0;
	g_Infect[id] = 0;
	g_Damage[id] = 0;
}

/* ------------------------------------------------------------------ result */

/* top "size" connected players by value (values above 0 only); returns how many were found */
find_top(const values[], list[], size)
{
	new found, pick, id, best, k, j, bool:taken;
	for (k = 0; k < size; k++)
	{
		pick = 0;
		best = 0;
		for (id = 1; id <= g_MaxPlayers; id++)
		{
			if (values[id] <= best || !is_user_connected(id))
				continue;
			taken = false;
			for (j = 0; j < found; j++)
			{
				if (list[j] == id)
					taken = true;
			}
			if (!taken)
			{
				pick = id;
				best = values[id];
			}
		}
		if (!pick)
			break;
		list[found++] = pick;
	}
	return found;
}

format_value(value, out[], len)
{
	if (value >= g_CompactAbove)
		formatex(out, len, "%.1fk", float(value) / 1000.0);
	else
		formatex(out, len, "%d", value);
}

/* adds one category (title + the top players) to the text, in the language of "id" */
add_category(id, text[], len, const key[], const values[])
{
	new list[MAX_LIST], count = find_top(values, list, g_ListSize);
	if (!count)
		return;

	new catname[48], line[96], name[32], val[16], i;
	formatex(catname, charsmax(catname), "%L", id, key);

	if (g_ListSize == 1)
	{
		get_user_name(list[0], name, charsmax(name));
		format_value(values[list[0]], val, charsmax(val));
		formatex(line, charsmax(line), "%L^n", id, "ZPRU_LEADERS_LINE_ONE", catname, name, val);
		add(text, len, line);
		return;
	}

	formatex(line, charsmax(line), "%L^n", id, "ZPRU_LEADERS_CATEGORY", catname);
	add(text, len, line);
	for (i = 0; i < count; i++)
	{
		get_user_name(list[i], name, charsmax(name));
		format_value(values[list[i]], val, charsmax(val));
		formatex(line, charsmax(line), "%L^n", id, "ZPRU_LEADERS_LINE_ROW", i + 1, name, val);
		add(text, len, line);
	}
}

build_text(id, text[], len)
{
	formatex(text, len, "%L^n", id, "ZPRU_LEADERS_TITLE");
	if (g_UseKills)
		add_category(id, text, len, "ZPRU_LEADERS_CAT_KILLS", g_Kills);
	if (g_UseInfections)
		add_category(id, text, len, "ZPRU_LEADERS_CAT_INFECT", g_Infect);
	if (g_UseDamage)
		add_category(id, text, len, "ZPRU_LEADERS_CAT_DAMAGE", g_Damage);
}

/* the whole summary, to one player or (target 0) to everybody */
show_leaders(target)
{
	new text[420], id;
	zpru_hud_set(ZPRU_ZONE_SUMMARY, g_Color, g_Hold, 1);
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_connected(id) || is_user_bot(id) || (target && id != target))
			continue;
		build_text(id, text, charsmax(text));
		show_hudmessage(id, "%s", text);
	}
}

public ev_round_end()
{
	if (g_Shown)
		return;
	g_Shown = true;

	/* nobody did anything this round (warm-up, instant end): stay quiet */
	new k[1], i[1], d[1];
	new killer = find_top(g_Kills, k, 1) ? k[0] : 0;
	new infector = find_top(g_Infect, i, 1) ? i[0] : 0;
	new damager = find_top(g_Damage, d, 1) ? d[0] : 0;
	if (!killer && !infector && !damager)
		return;

	show_leaders(0);

	new ret;
	ExecuteForward(g_Fwd, ret, killer, infector, damager);
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_LEADERS_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_LEADERS_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new arg[8];
	read_argv(1, arg, charsmax(arg));

	/* the current leaders on the admin's own screen */
	if (equali(arg, "show") && id >= 1 && id <= g_MaxPlayers)
	{
		show_leaders(id);
		return PLUGIN_HANDLED;
	}

	new yn[24];
	console_print(id, "%L", id, "ZPRU_LEADERS_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_LEADERS_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_LEADERS_T_RULES", g_UseKills ? 1 : 0, g_UseInfections ? 1 : 0, g_UseDamage ? 1 : 0);
	console_print(id, "%L", id, "ZPRU_LEADERS_T_LAYOUT", g_ListSize, g_Hold, g_CompactAbove);
	console_print(id, "%L", id, "ZPRU_LEADERS_T_YOU", g_Kills[id], g_Infect[id], g_Damage[id]);
	console_print(id, "%L", id, "ZPRU_LEADERS_T_HELP");
	return PLUGIN_HANDLED;
}
