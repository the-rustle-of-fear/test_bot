/*================================================================================
	[ZPRU] Damage HUD (с поддержкой FFA)
================================================================================*/
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <hamsandwich>
#include <cs_ham_bots_api>
#include <zp50_core>
#include <zpru>

#define PLUGIN_ID	"dmghud"
#define TASK_SHOW	100

const Float:SHOW_DELAY = 0.05;

new bool:g_HumansHitZombies = true, bool:g_ZombiesHitHumans = true;
new bool:g_HumansHitHumans = true, bool:g_ZombiesHitZombies = true;
new bool:g_ShowKills = true;
new Float:g_Window = 1.2, Float:g_Hold = 1.5;
new g_CompactAbove = 1000;
new ZpruColor:g_HitColor = ZPRU_COLOR_REWARD, ZpruColor:g_KillColor = ZPRU_COLOR_WARNING;
new bool:g_CfgOk;

new g_MaxPlayers;
new g_HpBefore[33];
new g_Last[33], g_Total[33], g_VictimHp[33];
new Float:g_LastTime[33];
new bool:g_VictimZombie[33], bool:g_Killed[33];

public plugin_init()
{
	register_plugin("ZPRU Damage HUD", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);
	load_config();
	g_MaxPlayers = get_maxplayers();

	RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage_Pre");
	RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage_Post", 1);

	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON) json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_DMGHUD_LOG_NOCONF", "dmghud.json");
		return;
	}
	g_CfgOk = true;
	zpru_cfg_bool(j, "humans_hit_zombies", g_HumansHitZombies);
	zpru_cfg_bool(j, "zombies_hit_humans", g_ZombiesHitHumans);
	zpru_cfg_bool(j, "humans_hit_humans", g_HumansHitHumans);
	zpru_cfg_bool(j, "zombies_hit_zombies", g_ZombiesHitZombies);
	zpru_cfg_bool(j, "show_kills", g_ShowKills);
	zpru_cfg_float(j, "window", g_Window);
	zpru_cfg_float(j, "hold", g_Hold);
	zpru_cfg_int(j, "compact_above", g_CompactAbove);

	new cname[16];
	zpru_cfg_str(j, "color", cname, charsmax(cname));
	g_HitColor = zpru_color_index(cname, g_HitColor);
	cname[0] = 0;
	zpru_cfg_str(j, "kill_color", cname, charsmax(cname));
	g_KillColor = zpru_color_index(cname, g_KillColor);
	json_free(j);

	if (g_Window < 0.2) g_Window = 0.2;
	if (g_Hold < 0.3) g_Hold = 0.3;
	g_CompactAbove = max(g_CompactAbove, 100);
}

public fw_TakeDamage_Pre(victim, inflictor, attacker, Float:damage, damagebits)
{
	new Float:hp;
	pev(victim, pev_health, hp);
	g_HpBefore[victim] = floatround(hp);
}

public fw_TakeDamage_Post(victim, inflictor, attacker, Float:damage, damagebits)
{
	if (attacker < 1 || attacker > g_MaxPlayers || victim == attacker || !is_user_connected(attacker) || is_user_bot(attacker))
		return;

	new Float:hp;
	pev(victim, pev_health, hp);
	new dealt = g_HpBefore[victim] - floatround(hp);
	if (dealt < 1)
		return;

	new bool:victim_zombie = zp_core_is_zombie(victim) ? true : false;
	new bool:attacker_zombie = zp_core_is_zombie(attacker) ? true : false;
	
	// Проверка на разрешенный урон
	if (!get_cvar_num("zpru_ffa_active")) {
		if (victim_zombie && !attacker_zombie && !g_HumansHitZombies) return;
		if (!victim_zombie && attacker_zombie && !g_ZombiesHitHumans) return;
		if (!victim_zombie && !attacker_zombie && !g_HumansHitHumans) return;
		if (victim_zombie && attacker_zombie && !g_ZombiesHitZombies) return;
	}

	new Float:now = get_gametime();
	if (now - g_LastTime[attacker] > g_Window)
		g_Total[attacker] = 0;
	g_LastTime[attacker] = now;
	g_Total[attacker] += dealt;
	g_Last[attacker] = dealt;
	g_VictimHp[attacker] = (hp > 0.0) ? floatround(hp) : 0;
	g_VictimZombie[attacker] = victim_zombie;
	g_Killed[attacker] = (hp <= 0.0);

	if (!task_exists(attacker + TASK_SHOW))
		set_task(SHOW_DELAY, "task_show", attacker + TASK_SHOW);
}

format_hp(hp, out[], len)
{
	if (hp >= g_CompactAbove)
		formatex(out, len, "%.1fk", float(hp) / 1000.0);
	else
		formatex(out, len, "%d", hp);
}

public task_show(taskid)
{
	new id = taskid - TASK_SHOW;
	if (!is_user_connected(id))
		return;
	draw(id, g_Last[id], g_Total[id], g_VictimHp[id], g_VictimZombie[id], g_Killed[id]);
}

draw(id, last, total, hp, bool:zombie, bool:killed)
{
	new hptext[16];
	format_hp(hp, hptext, charsmax(hptext));

	if (killed && g_ShowKills)
	{
		zpru_hud_set(ZPRU_ZONE_CROSSHAIR, g_KillColor, g_Hold);
		show_hudmessage(id, "%L", id, "ZPRU_DMGHUD_KILL", last, total);
		return;
	}

	zpru_hud_set(ZPRU_ZONE_CROSSHAIR, g_HitColor, g_Hold);
	if (zombie)
		show_hudmessage(id, "%L", id, "ZPRU_DMGHUD_HIT_ZOMBIE", last, total, hptext);
	else
		show_hudmessage(id, "%L", id, "ZPRU_DMGHUD_HIT_HUMAN", last, total, hptext);
}

public client_disconnected(id)
{
	remove_task(id + TASK_SHOW);
	g_Total[id] = 0;
}

yesno(id, bool:value, out[], len)
{
	if (value) formatex(out, len, "%L", id, "ZPRU_DMGHUD_YES");
	else formatex(out, len, "%L", id, "ZPRU_DMGHUD_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new arg[8];
	read_argv(1, arg, charsmax(arg));

	if (equali(arg, "demo") && id >= 1 && id <= g_MaxPlayers)
	{
		draw(id, 45, 120, 1230, true, false);
		return PLUGIN_HANDLED;
	}

	new yn[24];
	console_print(id, "%L", id, "ZPRU_DMGHUD_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_DMGHUD_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_DMGHUD_T_RULES", g_HumansHitZombies ? 1 : 0, g_ZombiesHitHumans ? 1 : 0, g_ShowKills ? 1 : 0);
	console_print(id, "%L", id, "ZPRU_DMGHUD_T_TIMING", g_Window, g_Hold, g_CompactAbove);
	console_print(id, "%L", id, "ZPRU_DMGHUD_T_HELP");
	return PLUGIN_HANDLED;
}