/*
 * ZPRU Item: Traps
 * Hidden traps for BOTH teams. Each trap type is a ZP extra item. A bought trap goes into your stock; open the
 * trap menu (say /traps or the command zpru_traps) and pick a type to plant it on the floor where you stand.
 * An enemy who walks over it springs it. Eight effects: Bury, Slap, Death, Blind, Slow, Math, Drug, Hiccup.
 * Two helper items: Trap Goggles (you see enemy traps) and Trap Immunity (traps ignore you this round).
 * Traps are plain data, not entities: they cost nothing while nobody walks near them. Only you (and goggle
 * owners) see markers on them. Every effect is made by code; the one stock sprite is used for the markers.
 * Config : configs/zpru_custom/item_traps.json
 * Lang   : data/lang/zpru_custom/zpru_item_traps.txt
 * Test   : zpru_test_item_traps  (status) | zpru_test_item_traps give   (gives you one of every trap)
 * Load order: after zpru_core, zp50_core, zp50_items and zp50_ammopacks.
 */
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <hamsandwich>
#include <cs_ham_bots_api>
#include <cs_maxspeed_api>
#include <zp50_core>
#include <zp50_items>
#include <zp50_ammopacks>
#include <zpru_fx>
#include <zpru>

#define PLUGIN_ID	"item_traps"

/* the eight trap types, then the two helper items */
#define T_BURY		0
#define T_SLAP		1
#define T_DEATH		2
#define T_BLIND		3
#define T_SLOW		4
#define T_MATH		5
#define T_DRUG		6
#define T_HICCUP	7
#define TRAPS		8
#define X_GOGGLES	8
#define X_IMMUNITY	9
#define ITEMS		10

#define TASK_END	100
#define TASK_PULSE	200
#define TASK_MARKER	300
#define TASK_SCAN	400

new const g_Key[ITEMS][] = { "bury", "slap", "death", "blind", "slow", "math", "drug", "hiccup", "goggles", "immunity" };

/* cosmetic timings only (not balance) */
const Float:SCAN_INTERVAL = 0.2;
const Float:MARKER_INTERVAL = 1.0;
const Float:PULSE_INTERVAL = 0.5;
const MAX_MARKERS = 24;

/* ---- config (defaults are used when item_traps.json or a key is missing) ---- */
new g_ItemName[ITEMS][32] = { "Trap: Bury", "Trap: Slap", "Trap: Death", "Trap: Blind", "Trap: Slow", "Trap: Math", "Trap: Drug", "Trap: Hiccup", "Trap Goggles", "Trap Immunity" };
new g_Cost[ITEMS] = { 8, 2, 15, 10, 5, 7, 10, 8, 5, 8 };
new bool:g_Enabled[ITEMS] = { true, true, true, true, true, true, true, true, true, true };
new Float:g_Duration[TRAPS] = { 6.0, 0.0, 0.0, 6.0, 8.0, 15.0, 10.0, 15.0 };
new Float:g_SlapFraction = 0.5, Float:g_SlapPower = 300.0, Float:g_SlowSpeed = 0.5;
new g_MathMax = 20;
new Float:g_HiccupMin = 1.0, Float:g_HiccupMax = 3.0, Float:g_HiccupJump = 260.0;
new g_MaxBought = 5, g_MaxPlanted = 5, g_MaxTotal = 24, g_AmmoReward = 2;
new Float:g_TriggerRadius = 50.0, Float:g_MarkerRadius = 600.0, Float:g_SpareTime = 2.0, Float:g_MinGap = 60.0;
new g_ChatCmd[24] = "/traps";
new g_PlantSound[64] = "weapons/c4_plant.wav";
new g_Color[3], g_OwnColor[3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new bool:g_CfgOk;

/* ---- state ---- */
new g_ItemId[ITEMS];
new g_Sprite, g_MaxPlayers;
new g_Stock[33][TRAPS], g_Bought[33];
new g_Goggles, g_Immune;
new g_Effect[33];			/* trap type the player is under, or -1 */
new Float:g_FreeAt[33];			/* no new trap before this time */
new Float:g_SavedZ[33];			/* bury: where the player is brought back to */
new g_Answer[33];			/* math: the expected answer */
new Array:g_TOrigin, Array:g_TOwner, Array:g_TType, Array:g_TZombie;

public plugin_precache()
{
	register_plugin("ZPRU Item: Traps", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);
	g_MaxPlayers = get_maxplayers();
	g_TOrigin = ArrayCreate(3);
	g_TOwner = ArrayCreate(1);
	g_TType = ArrayCreate(1);
	g_TZombie = ArrayCreate(1);
	zpru_ui_color(ZPRU_COLOR_WARNING, g_Color[0], g_Color[1], g_Color[2]);
	zpru_ui_color(ZPRU_COLOR_HUMAN, g_OwnColor[0], g_OwnColor[1], g_OwnColor[2]);

	load_config();

	if (g_SpriteName[0] && file_exists(g_SpriteName))
		g_Sprite = precache_model(g_SpriteName);
	if (g_PlantSound[0])
	{
		new path[96];
		formatex(path, charsmax(path), "sound/%s", g_PlantSound);
		if (file_exists(path))
			precache_sound(g_PlantSound);
		else
			g_PlantSound[0] = 0;
	}

	new i;
	for (i = 0; i < ITEMS; i++)
		g_ItemId[i] = g_Enabled[i] ? zp_items_register(g_ItemName[i], g_Cost[i]) : ZP_INVALID_ITEM;
}

public plugin_init()
{
	register_event("HLTV", "ev_new_round", "a", "1=0", "2=0");
	RegisterHam(Ham_Killed, "player", "fw_Killed_Post", 1);
	RegisterHamBots(Ham_Killed, "fw_Killed_Post", 1);

	register_clcmd("zpru_traps", "clcmd_menu");
	if (g_ChatCmd[0])
	{
		new cmd[40];
		formatex(cmd, charsmax(cmd), "say %s", g_ChatCmd);
		register_clcmd(cmd, "clcmd_menu");
		formatex(cmd, charsmax(cmd), "say_team %s", g_ChatCmd);
		register_clcmd(cmd, "clcmd_menu");
	}
	register_clcmd("say", "clcmd_say");
	register_clcmd("say_team", "clcmd_say");

	set_task(SCAN_INTERVAL, "task_scan", TASK_SCAN, _, _, "b");
	set_task(MARKER_INTERVAL, "task_markers", TASK_MARKER, _, _, "b");

	new id;
	for (id = 0; id < 33; id++)
		g_Effect[id] = -1;

	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_ITEM_TRAPS_LOG_NOCONF", "item_traps.json");
		return;
	}
	g_CfgOk = true;
	zpru_cfg_int(j, "max_bought_per_round", g_MaxBought);
	zpru_cfg_int(j, "max_planted_per_player", g_MaxPlanted);
	zpru_cfg_int(j, "max_total", g_MaxTotal);
	zpru_cfg_int(j, "ammo_reward", g_AmmoReward);
	zpru_cfg_float(j, "trigger_radius", g_TriggerRadius);
	zpru_cfg_float(j, "marker_radius", g_MarkerRadius);
	zpru_cfg_float(j, "spare_time", g_SpareTime);
	zpru_cfg_float(j, "min_gap", g_MinGap);
	zpru_cfg_str(j, "chat_command", g_ChatCmd, charsmax(g_ChatCmd));
	zpru_cfg_str(j, "plant_sound", g_PlantSound, charsmax(g_PlantSound));
	zpru_cfg_str(j, "sprite", g_SpriteName, charsmax(g_SpriteName));

	new i, key[48], cname[16];
	for (i = 0; i < ITEMS; i++)
	{
		formatex(key, charsmax(key), "%s.name", g_Key[i]);
		zpru_cfg_str(j, key, g_ItemName[i], charsmax(g_ItemName[]));
		formatex(key, charsmax(key), "%s.cost", g_Key[i]);
		zpru_cfg_int(j, key, g_Cost[i]);
		formatex(key, charsmax(key), "%s.enabled", g_Key[i]);
		zpru_cfg_bool(j, key, g_Enabled[i]);
		g_Cost[i] = max(g_Cost[i], 0);
		if (i < TRAPS)
		{
			formatex(key, charsmax(key), "%s.duration", g_Key[i]);
			zpru_cfg_float(j, key, g_Duration[i]);
		}
	}
	zpru_cfg_float(j, "slap.health_fraction", g_SlapFraction);
	zpru_cfg_float(j, "slap.power", g_SlapPower);
	zpru_cfg_float(j, "slow.speed", g_SlowSpeed);
	zpru_cfg_int(j, "math.max_number", g_MathMax);
	zpru_cfg_float(j, "hiccup.interval_min", g_HiccupMin);
	zpru_cfg_float(j, "hiccup.interval_max", g_HiccupMax);
	zpru_cfg_float(j, "hiccup.jump", g_HiccupJump);
	zpru_cfg_str(j, "color", cname, charsmax(cname));
	zpru_color_by_name(cname, g_Color[0], g_Color[1], g_Color[2]);
	json_free(j);

	g_MaxBought = clamp(g_MaxBought, 1, 50);
	g_MaxPlanted = clamp(g_MaxPlanted, 1, 32);
	g_MaxTotal = clamp(g_MaxTotal, 1, 64);
	g_AmmoReward = max(g_AmmoReward, 0);
	g_TriggerRadius = floatclamp(g_TriggerRadius, 20.0, 200.0);
	g_MarkerRadius = floatclamp(g_MarkerRadius, 100.0, 3000.0);
	g_SpareTime = floatclamp(g_SpareTime, 0.0, 30.0);
	g_MinGap = floatclamp(g_MinGap, 0.0, 300.0);
	g_SlapFraction = floatclamp(g_SlapFraction, 0.05, 1.0);
	g_SlapPower = floatclamp(g_SlapPower, 0.0, 1000.0);
	g_SlowSpeed = floatclamp(g_SlowSpeed, 0.1, 1.0);
	g_MathMax = clamp(g_MathMax, 3, 99);
	g_HiccupMin = floatclamp(g_HiccupMin, 0.3, 10.0);
	g_HiccupMax = floatclamp(g_HiccupMax, g_HiccupMin, 20.0);
	g_HiccupJump = floatclamp(g_HiccupJump, 50.0, 800.0);
	for (i = 0; i < TRAPS; i++)
		g_Duration[i] = floatclamp(g_Duration[i], 0.0, 7.0 * (i == T_MATH || i == T_HICCUP ? 3.0 : 1.0));
}

/* --------------------------------------------------------------- ZP items */

item_index(itemid)
{
	new i;
	for (i = 0; i < ITEMS; i++)
	{
		if (g_ItemId[i] != ZP_INVALID_ITEM && g_ItemId[i] == itemid)
			return i;
	}
	return -1;
}

public zp_fw_items_select_pre(id, itemid, ignorecost)
{
	new k = item_index(itemid);
	if (k < 0)
		return ZP_ITEM_AVAILABLE;

	/* for both teams; limited per round, and the helper items only once */
	if (k < TRAPS && g_Bought[id] >= g_MaxBought)
		return ZP_ITEM_NOT_AVAILABLE;
	if (k == X_GOGGLES && (g_Goggles & (1 << (id & 31))))
		return ZP_ITEM_NOT_AVAILABLE;
	if (k == X_IMMUNITY && (g_Immune & (1 << (id & 31))))
		return ZP_ITEM_NOT_AVAILABLE;
	return ZP_ITEM_AVAILABLE;
}

public zp_fw_items_select_post(id, itemid, ignorecost)
{
	new k = item_index(itemid);
	if (k < 0)
		return;

	if (k == X_GOGGLES)
	{
		g_Goggles |= (1 << (id & 31));
		hint(id, "ZPRU_ITEM_TRAPS_H_GOGGLES", 0);
	}
	else if (k == X_IMMUNITY)
	{
		g_Immune |= (1 << (id & 31));
		hint(id, "ZPRU_ITEM_TRAPS_H_IMMUNITY", 0);
	}
	else
	{
		g_Stock[id][k]++;
		g_Bought[id]++;
		new name[40];
		trap_name(id, k, name, charsmax(name));
		hint_name(id, "ZPRU_ITEM_TRAPS_H_BOUGHT", name, g_Stock[id][k]);
	}
}

/* ------------------------------------------------------------------- menu */

trap_name(id, k, out[], len)
{
	new key[48], up[16];
	copy(up, charsmax(up), g_Key[k]);
	strtoupper(up);
	formatex(key, charsmax(key), "ZPRU_ITEM_TRAPS_NAME_%s", up);
	formatex(out, len, "%L", id, key);
}

public clcmd_menu(id)
{
	if (id)
		open_menu(id);
	return PLUGIN_HANDLED;
}

open_menu(id)
{
	if (!is_user_alive(id))
		return;

	new total, k;
	for (k = 0; k < TRAPS; k++)
		total += g_Stock[id][k];
	if (!total)
	{
		hint(id, "ZPRU_ITEM_TRAPS_H_NOSTOCK", 0);
		return;
	}

	new title[64], label[96], name[40], info[8], text[24];
	formatex(title, charsmax(title), "\y%L", id, "ZPRU_ITEM_TRAPS_MENU_TITLE");
	new menu = menu_create(title, "menu_handler");
	for (k = 0; k < TRAPS; k++)
	{
		if (g_Stock[id][k] < 1)
			continue;
		trap_name(id, k, name, charsmax(name));
		formatex(label, charsmax(label), "%L", id, "ZPRU_ITEM_TRAPS_MENU_ITEM", name, g_Stock[id][k]);
		num_to_str(k, info, charsmax(info));
		menu_additem(menu, label, info);
	}
	formatex(text, charsmax(text), "%L", id, "ZPRU_ITEM_TRAPS_MENU_BACK");
	menu_setprop(menu, MPROP_BACKNAME, text);
	formatex(text, charsmax(text), "%L", id, "ZPRU_ITEM_TRAPS_MENU_NEXT");
	menu_setprop(menu, MPROP_NEXTNAME, text);
	formatex(text, charsmax(text), "%L", id, "ZPRU_ITEM_TRAPS_MENU_CLOSE");
	menu_setprop(menu, MPROP_EXITNAME, text);
	menu_display(id, menu, 0);
}

public menu_handler(id, menu, item)
{
	if (item == MENU_EXIT)
	{
		menu_destroy(menu);
		return PLUGIN_HANDLED;
	}
	new info[8], name[8], access, cb;
	menu_item_getinfo(menu, item, access, info, charsmax(info), name, charsmax(name), cb);
	menu_destroy(menu);
	plant(id, str_to_num(info));
	return PLUGIN_HANDLED;
}

/* --------------------------------------------------------------- planting */

count_planted(id)
{
	new i, n;
	for (i = 0; i < ArraySize(g_TOwner); i++)
	{
		if (ArrayGetCell(g_TOwner, i) == id)
			n++;
	}
	return n;
}

plant(id, k)
{
	if (k < 0 || k >= TRAPS || !is_user_alive(id))
		return;
	if (g_Stock[id][k] < 1)
	{
		hint(id, "ZPRU_ITEM_TRAPS_H_NOSTOCK", 0);
		return;
	}
	if (ArraySize(g_TOwner) >= g_MaxTotal || count_planted(id) >= g_MaxPlanted)
	{
		hint(id, "ZPRU_ITEM_TRAPS_H_LIMIT", count_planted(id));
		return;
	}
	if (!(pev(id, pev_flags) & FL_ONGROUND))
	{
		hint(id, "ZPRU_ITEM_TRAPS_H_GROUND", 0);
		return;
	}

	/* on the floor under his feet, not on top of another trap */
	new Float:me[3], Float:feet[3], Float:o[3], i;
	pev(id, pev_origin, me);
	feet[0] = me[0];
	feet[1] = me[1];
	feet[2] = me[2] - 36.0;
	for (i = 0; i < ArraySize(g_TOwner); i++)
	{
		ArrayGetArray(g_TOrigin, i, o);
		if (get_distance_f(feet, o) < g_MinGap)
		{
			hint(id, "ZPRU_ITEM_TRAPS_H_CLOSE", 0);
			return;
		}
	}

	ArrayPushArray(g_TOrigin, feet);
	ArrayPushCell(g_TOwner, id);
	ArrayPushCell(g_TType, k);
	ArrayPushCell(g_TZombie, zp_core_is_zombie(id) ? 1 : 0);
	g_Stock[id][k]--;

	new ifeet[3], name[40];
	FVecIVec(feet, ifeet);
	zpru_fx_ring(ifeet, g_Sprite, g_OwnColor[0], g_OwnColor[1], g_OwnColor[2], 50, 4, 8, 120);
	if (g_PlantSound[0])
		emit_sound(id, CHAN_STATIC, g_PlantSound, 0.6, ATTN_NORM, 0, PITCH_NORM);
	trap_name(id, k, name, charsmax(name));
	hint_name(id, "ZPRU_ITEM_TRAPS_H_PLANTED", name, count_planted(id));
}

/* ----------------------------------------------------------------- markers */

/* once a second: his own traps, or every enemy trap if he wears the goggles, as a column of light only HE sees */
public task_markers()
{
	new n = ArraySize(g_TOwner);
	if (!n || !g_Sprite)
		return;

	new id, i, drawn, Float:me[3], Float:o[3], io[3], bool:goggles, owner, zombie;
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_alive(id) || is_user_bot(id))
			continue;
		goggles = (g_Goggles & (1 << (id & 31))) ? true : false;
		drawn = 0;
		pev(id, pev_origin, me);
		for (i = 0; i < n && drawn < MAX_MARKERS; i++)
		{
			owner = ArrayGetCell(g_TOwner, i);
			zombie = ArrayGetCell(g_TZombie, i);
			if (owner != id && !(goggles && (zp_core_is_zombie(id) ? 1 : 0) != zombie))
				continue;
			ArrayGetArray(g_TOrigin, i, o);
			if (get_distance_f(me, o) > g_MarkerRadius)
				continue;
			FVecIVec(o, io);
			if (owner == id)
				zpru_fx_marker(id, io, g_Sprite, g_OwnColor[0], g_OwnColor[1], g_OwnColor[2], 40, 6);
			else
				zpru_fx_marker(id, io, g_Sprite, g_Color[0], g_Color[1], g_Color[2], 40, 6);
			drawn++;
		}
	}
}

/* ----------------------------------------------------------------- triggering */

/* five times a second: does any enemy stand on a trap? */
public task_scan()
{
	new n = ArraySize(g_TOwner);
	if (!n)
		return;

	new i, id, Float:now = get_gametime(), Float:o[3], Float:p[3], Float:dx, Float:dy, Float:dz, bool:trapzombie;
	for (i = n - 1; i >= 0; i--)
	{
		ArrayGetArray(g_TOrigin, i, o);
		trapzombie = ArrayGetCell(g_TZombie, i) ? true : false;
		for (id = 1; id <= g_MaxPlayers; id++)
		{
			if (!is_user_alive(id) || g_Effect[id] >= 0 || now < g_FreeAt[id] || (g_Immune & (1 << (id & 31))))
				continue;
			if (id == ArrayGetCell(g_TOwner, i) || (zp_core_is_zombie(id) ? true : false) == trapzombie)
				continue;
			pev(id, pev_origin, p);
			dx = p[0] - o[0];
			dy = p[1] - o[1];
			dz = p[2] - 36.0 - o[2];
			if (dx * dx + dy * dy > g_TriggerRadius * g_TriggerRadius || floatabs(dz) > 40.0)
				continue;

			spring(i, id);
			break;
		}
	}
}

/* the trap at index i is sprung by the victim: remove it, show it, apply the effect, pay the owner */
spring(i, victim)
{
	new Float:o[3], io[3], owner = ArrayGetCell(g_TOwner, i), k = ArrayGetCell(g_TType, i);
	ArrayGetArray(g_TOrigin, i, o);
	FVecIVec(o, io);
	ArrayDeleteItem(g_TOrigin, i);
	ArrayDeleteItem(g_TOwner, i);
	ArrayDeleteItem(g_TType, i);
	ArrayDeleteItem(g_TZombie, i);

	io[2] += 10;
	zpru_fx_ring(io, g_Sprite, g_Color[0], g_Color[1], g_Color[2], 90, 6, 14, 200);
	zpru_fx_sparks(io);
	zpru_fx_flash(io, g_Color[0], g_Color[1], g_Color[2], 30, 6, 25);

	new attacker = (owner >= 1 && owner <= g_MaxPlayers && is_user_connected(owner)) ? owner : 0;
	if (attacker && g_AmmoReward > 0)
		zp_ammopacks_set(attacker, zp_ammopacks_get(attacker) + g_AmmoReward);

	new name[40];
	trap_name(victim, k, name, charsmax(name));
	hint_name(victim, "ZPRU_ITEM_TRAPS_H_TRIGGERED", name, 0);
	if (attacker)
	{
		trap_name(attacker, k, name, charsmax(name));
		hint_name(attacker, "ZPRU_ITEM_TRAPS_H_YOURS", name, 0);
	}
	begin_effect(victim, k, attacker);
}

/* -------------------------------------------------------------------- effects */

begin_effect(id, k, attacker)
{
	g_Effect[id] = k;
	remove_task(id + TASK_END);
	remove_task(id + TASK_PULSE);

	switch (k)
	{
		case T_BURY:
		{
			new Float:o[3];
			pev(id, pev_origin, o);
			g_SavedZ[id] = o[2];
			o[2] -= 40.0;
			set_pev(id, pev_origin, o);
			set_pev(id, pev_flags, pev(id, pev_flags) | FL_FROZEN);
		}
		case T_SLAP:
		{
			new Float:hp, Float:v[3];
			pev(id, pev_health, hp);
			set_pev(id, pev_health, floatmax(1.0, hp * g_SlapFraction));
			v[0] = random_float(-1.0, 1.0) * g_SlapPower;
			v[1] = random_float(-1.0, 1.0) * g_SlapPower;
			v[2] = 250.0;
			set_pev(id, pev_velocity, v);
			zpru_fx_shake(id, 12.0, 1.0, 4.0);
		}
		case T_DEATH:
		{
			ExecuteHamB(Ham_Killed, id, attacker, 0);
		}
		case T_BLIND:
		{
			zpru_screen_flash(id, 255, 255, 255, 255, 0.5, g_Duration[T_BLIND]);
		}
		case T_SLOW:
		{
			cs_set_player_maxspeed(id, g_SlowSpeed, true);
		}
		case T_MATH:
		{
			set_pev(id, pev_flags, pev(id, pev_flags) | FL_FROZEN);
			new a = random_num(2, g_MathMax), b = random_num(2, g_MathMax), op = random_num(0, 2);
			g_Answer[id] = (op == 0) ? a + b : ((op == 1) ? a - b : a * b);
			new sign[2];
			sign[0] = (op == 0) ? '+' : ((op == 1) ? '-' : '*');
			set_math_text(id, a, sign, b);
			set_task(PULSE_INTERVAL * 2.0, "task_pulse", id + TASK_PULSE, _, _, "b");
		}
		case T_DRUG, T_HICCUP:
		{
			set_task(k == T_DRUG ? PULSE_INTERVAL : random_float(g_HiccupMin, g_HiccupMax), "task_pulse", id + TASK_PULSE);
		}
	}

	if (k != T_DEATH && k != T_SLAP)
		set_task(g_Duration[k], "task_end", id + TASK_END);
	else
		g_Effect[id] = -1;

	g_FreeAt[id] = get_gametime() + g_SpareTime + (g_Duration[k] > 0.0 ? g_Duration[k] : 0.0);
}

new g_MathText[33][24];

set_math_text(id, a, const sign[], b)
{
	formatex(g_MathText[id], charsmax(g_MathText[]), "%d %s %d", a, sign, b);
}

/* repeating bits of the longer effects: the math reminder, the drug haze, the hiccup jumps */
public task_pulse(taskid)
{
	new id = taskid - TASK_PULSE;
	if (!is_user_alive(id) || g_Effect[id] < 0)
		return;

	switch (g_Effect[id])
	{
		case T_MATH:
		{
			zpru_hud_set(ZPRU_ZONE_SUMMARY, ZPRU_COLOR_WARNING, 1.2);
			show_hudmessage(id, "%L", id, "ZPRU_ITEM_TRAPS_H_MATH", g_MathText[id]);
		}
		case T_DRUG:
		{
			new Float:punch[3];
			punch[0] = random_float(-8.0, 8.0);
			punch[1] = random_float(-8.0, 8.0);
			set_pev(id, pev_punchangle, punch);
			zpru_screen_flash(id, random_num(40, 255), random_num(40, 255), random_num(40, 255), 110, 0.4, 0.1);
			set_task(PULSE_INTERVAL, "task_pulse", id + TASK_PULSE);
		}
		case T_HICCUP:
		{
			new Float:v[3];
			pev(id, pev_velocity, v);
			v[2] += g_HiccupJump;
			set_pev(id, pev_velocity, v);
			zpru_fx_shake(id, 3.0, 0.4, 6.0);
			set_task(random_float(g_HiccupMin, g_HiccupMax), "task_pulse", id + TASK_PULSE);
		}
	}
}

public task_end(taskid)
{
	end_effect(taskid - TASK_END);
}

end_effect(id)
{
	remove_task(id + TASK_END);
	remove_task(id + TASK_PULSE);
	new k = g_Effect[id];
	g_Effect[id] = -1;
	if (k < 0 || !is_user_connected(id))
		return;

	switch (k)
	{
		case T_BURY:
		{
			new Float:o[3];
			pev(id, pev_origin, o);
			o[2] = g_SavedZ[id];
			set_pev(id, pev_origin, o);
			set_pev(id, pev_flags, pev(id, pev_flags) & ~FL_FROZEN);
		}
		case T_SLOW:
		{
			cs_reset_player_maxspeed(id);
		}
		case T_MATH:
		{
			set_pev(id, pev_flags, pev(id, pev_flags) & ~FL_FROZEN);
		}
	}
}

/* chat while stuck on a math trap: a number is an answer (and is not shown to others) */
public clcmd_say(id)
{
	if (g_Effect[id] != T_MATH)
		return PLUGIN_CONTINUE;

	new text[16];
	read_args(text, charsmax(text));
	remove_quotes(text);
	trim(text);
	if (!text[0] || !(is_str_num(text) || (text[0] == '-' && is_str_num(text[1]))))
		return PLUGIN_CONTINUE;

	if (str_to_num(text) == g_Answer[id])
	{
		end_effect(id);
		hint(id, "ZPRU_ITEM_TRAPS_H_MATH_OK", 0);
	}
	else
		hint(id, "ZPRU_ITEM_TRAPS_H_MATH_WRONG", 0);
	return PLUGIN_HANDLED;
}

/* ------------------------------------------------------------------ cleanup */

/* traps, stock and one-round items belong to one round */
public ev_new_round()
{
	ArrayClear(g_TOrigin);
	ArrayClear(g_TOwner);
	ArrayClear(g_TType);
	ArrayClear(g_TZombie);
	new id;
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		end_effect(id);
		arrayset(g_Stock[id], 0, TRAPS);
		g_Bought[id] = 0;
		g_FreeAt[id] = 0.0;
	}
	g_Goggles = 0;
	g_Immune = 0;
}

public fw_Killed_Post(victim, attacker, shouldgib)
{
	end_effect(victim);
}

public client_disconnected(id)
{
	end_effect(id);
	arrayset(g_Stock[id], 0, TRAPS);
	g_Bought[id] = 0;
	g_Goggles &= ~(1 << (id & 31));
	g_Immune &= ~(1 << (id & 31));
}

/* hints in the low-centre HUD zone: the key takes one %d, or one %s and one %d */
hint(id, const key[], count)
{
	zpru_hud_set(ZPRU_ZONE_LOW_CENTRE, ZPRU_COLOR_HUMAN, 3.0);
	show_hudmessage(id, "%L", id, key, count);
}

hint_name(id, const key[], const name[], count)
{
	zpru_hud_set(ZPRU_ZONE_LOW_CENTRE, ZPRU_COLOR_HUMAN, 3.0);
	show_hudmessage(id, "%L", id, key, name, count);
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_ITEM_TRAPS_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_ITEM_TRAPS_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new arg[8], k;
	read_argv(1, arg, charsmax(arg));

	/* one of every trap type for the admin, to try the menu and the effects */
	if (equali(arg, "give") && id >= 1 && id <= g_MaxPlayers)
	{
		for (k = 0; k < TRAPS; k++)
			g_Stock[id][k]++;
		hint(id, "ZPRU_ITEM_TRAPS_H_GIVEN", 0);
		return PLUGIN_HANDLED;
	}

	new yn[24];
	console_print(id, "%L", id, "ZPRU_ITEM_TRAPS_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_ITEM_TRAPS_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_ITEM_TRAPS_T_LIMITS", g_MaxBought, g_MaxPlanted, g_MaxTotal, g_TriggerRadius);
	for (k = 0; k < ITEMS; k++)
	{
		yesno(id, g_Enabled[k], yn, charsmax(yn));
		console_print(id, "%L", id, "ZPRU_ITEM_TRAPS_T_ITEM", g_Key[k], g_ItemName[k], g_ItemId[k], g_Cost[k], yn);
	}
	yesno(id, bool:(g_Sprite != 0), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_ITEM_TRAPS_T_FX", g_SpriteName, yn);
	console_print(id, "%L", id, "ZPRU_ITEM_TRAPS_T_NOW", ArraySize(g_TOwner), count_planted(id));
	console_print(id, "%L", id, "ZPRU_ITEM_TRAPS_T_HELP", g_ChatCmd);
	return PLUGIN_HANDLED;
}
