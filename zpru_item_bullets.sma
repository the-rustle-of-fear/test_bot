/*
 * ZPRU Item: Elemental Bullets (Flame and Frost)
 * Two ZP extra items for humans. While you own them, every bullet that hurts a zombie sets it on fire and/or
 * freezes it, and every shot you fire draws a coloured tracer (orange for flame, blue for frost, alternating
 * when you own both). The burning and the freezing themselves are done by ZP's own fire and frost grenade
 * plugins through their natives, so they look and behave like the normal ZP effects. If one of those plugins
 * is not on the server, the matching item simply does not show.
 * Balance helpers: a hit only freezes when it is not within the "refreeze gap" of the last freeze (so a
 * machine gun cannot lock a zombie forever); Nemesis is spared by default; bullets last one life.
 * Config : configs/zpru_custom/item_bullets.json
 * Lang   : data/lang/zpru_custom/zpru_item_bullets.txt
 * Test   : zpru_test_item_bullets  (status) | zpru_test_item_bullets give   (gives you both kinds to try)
 * Load order: after zpru_core, zp50_core, zp50_items and ZP's fire/frost grenade plugins.
 */
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <hamsandwich>
#include <cs_ham_bots_api>
#include <zp50_core>
#include <zp50_items>
#include <zpru_fx>
#include <zpru>

/* ZP's own natives, declared here WITHOUT their include so the plugin still loads when a grenade plugin
 * is missing (the native filter below lets it through, and every call is guarded by LibraryExists). */
native zp_grenade_fire_set(id, set = true);
native zp_grenade_frost_set(id, set = true);
native zp_class_nemesis_get(id);

#define PLUGIN_ID	"item_bullets"
#define KINDS		2
#define K_FIRE		0
#define K_FROST		1
#define TASK_UNFIRE	100
#define TASK_UNFROST	200

new const g_Key[KINDS][] = { "fire", "frost" };
new const g_LibName[KINDS][] = { "zp50_grenade_fire", "zp50_grenade_frost" };

/* ---- config (defaults are used when item_bullets.json or a key is missing) ---- */
new g_ItemName[KINDS][32] = { "Flame Bullets", "Frost Bullets" };
new g_Cost[KINDS] = { 50, 75 };
new bool:g_Enabled[KINDS] = { true, true };
new Float:g_Duration[KINDS] = { 3.0, 1.0 };
new Float:g_Chance[KINDS] = { 1.0, 1.0 };
new Float:g_RefreezeGap = 2.0;
new bool:g_SpareNemesis = true, bool:g_Tracer = true, bool:g_HitFx = true;
new g_TracerWidth = 4;
new g_KindColor[KINDS][3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new bool:g_CfgOk;

/* ---- state ---- */
new g_ItemId[KINDS];
new bool:g_LibOk[KINDS], bool:g_NemesisLib;
new g_Sprite, g_MaxPlayers;
new g_Has[KINDS];
new g_LastWeapon[33], g_LastClip[33];
new bool:g_Alt[33];
new Float:g_NoFrostUntil[33];

public plugin_natives()
{
	set_native_filter("native_filter");
}

/* lets the plugin load when a ZP plugin we only talk to optionally is missing */
public native_filter(const name[], index, trap)
{
	if (!trap)
		return PLUGIN_CONTINUE;
	return PLUGIN_HANDLED;
}

public plugin_precache()
{
	register_plugin("ZPRU Item: Elemental Bullets", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);
	g_MaxPlayers = get_maxplayers();
	zpru_ui_color(ZPRU_COLOR_ZOMBIE, g_KindColor[K_FIRE][0], g_KindColor[K_FIRE][1], g_KindColor[K_FIRE][2]);
	zpru_ui_color(ZPRU_COLOR_HUMAN, g_KindColor[K_FROST][0], g_KindColor[K_FROST][1], g_KindColor[K_FROST][2]);

	load_config();

	if (g_SpriteName[0] && file_exists(g_SpriteName))
		g_Sprite = precache_model(g_SpriteName);

	new k;
	for (k = 0; k < KINDS; k++)
		g_ItemId[k] = g_Enabled[k] ? zp_items_register(g_ItemName[k], g_Cost[k]) : ZP_INVALID_ITEM;
}

public plugin_init()
{
	RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage_Post", 1);
	RegisterHamBots(Ham_TakeDamage, "fw_TakeDamage_Post", 1);
	register_event("CurWeapon", "ev_curweapon", "be", "1=1");
	register_event("HLTV", "ev_new_round", "a", "1=0", "2=0");

	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

/* the grenade plugins are all loaded by now: see which ones exist */
public plugin_cfg()
{
	new k;
	for (k = 0; k < KINDS; k++)
		g_LibOk[k] = bool:LibraryExists(g_LibName[k], LibType_Library);
	g_NemesisLib = bool:LibraryExists("zp50_class_nemesis", LibType_Library);
}

load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_ITEM_BULLETS_LOG_NOCONF", "item_bullets.json");
		return;
	}
	g_CfgOk = true;
	zpru_cfg_bool(j, "spare_nemesis", g_SpareNemesis);
	zpru_cfg_bool(j, "tracer", g_Tracer);
	zpru_cfg_bool(j, "hit_fx", g_HitFx);
	zpru_cfg_int(j, "tracer_width", g_TracerWidth);
	zpru_cfg_float(j, "frost.refreeze_gap", g_RefreezeGap);
	zpru_cfg_str(j, "sprite", g_SpriteName, charsmax(g_SpriteName));

	new k, key[48], cname[16];
	for (k = 0; k < KINDS; k++)
	{
		formatex(key, charsmax(key), "%s.name", g_Key[k]);
		zpru_cfg_str(j, key, g_ItemName[k], charsmax(g_ItemName[]));
		formatex(key, charsmax(key), "%s.cost", g_Key[k]);
		zpru_cfg_int(j, key, g_Cost[k]);
		formatex(key, charsmax(key), "%s.enabled", g_Key[k]);
		zpru_cfg_bool(j, key, g_Enabled[k]);
		formatex(key, charsmax(key), "%s.duration", g_Key[k]);
		zpru_cfg_float(j, key, g_Duration[k]);
		formatex(key, charsmax(key), "%s.chance", g_Key[k]);
		zpru_cfg_float(j, key, g_Chance[k]);
		formatex(key, charsmax(key), "%s.color", g_Key[k]);
		cname[0] = 0;
		zpru_cfg_str(j, key, cname, charsmax(cname));
		zpru_color_by_name(cname, g_KindColor[k][0], g_KindColor[k][1], g_KindColor[k][2]);

		g_Cost[k] = max(g_Cost[k], 0);
		g_Duration[k] = floatclamp(g_Duration[k], 0.2, 30.0);
		g_Chance[k] = floatclamp(g_Chance[k], 0.0, 1.0);
	}
	json_free(j);

	g_RefreezeGap = floatclamp(g_RefreezeGap, 0.0, 30.0);
	g_TracerWidth = clamp(g_TracerWidth, 1, 20);
}

/* --------------------------------------------------------------- ZP items */

item_kind(itemid)
{
	new k;
	for (k = 0; k < KINDS; k++)
	{
		if (g_ItemId[k] != ZP_INVALID_ITEM && g_ItemId[k] == itemid)
			return k;
	}
	return -1;
}

public zp_fw_items_select_pre(id, itemid, ignorecost)
{
	new k = item_kind(itemid);
	if (k < 0)
		return ZP_ITEM_AVAILABLE;

	/* a human item; hidden when the ZP plugin that does the burning/freezing is missing */
	if (zp_core_is_zombie(id) || !g_LibOk[k])
		return ZP_ITEM_DONT_SHOW;
	if (g_Has[k] & (1 << (id & 31)))
		return ZP_ITEM_NOT_AVAILABLE;
	return ZP_ITEM_AVAILABLE;
}

public zp_fw_items_select_post(id, itemid, ignorecost)
{
	new k = item_kind(itemid);
	if (k < 0)
		return;
	g_Has[k] |= (1 << (id & 31));
	if (k == K_FIRE)
		hint(id, "ZPRU_ITEM_BULLETS_H_FIRE");
	else
		hint(id, "ZPRU_ITEM_BULLETS_H_FROST");
}

/* ----------------------------------------------------------------- the shots */

owns_any(id)
{
	return ((g_Has[K_FIRE] | g_Has[K_FROST]) & (1 << (id & 31))) ? 1 : 0;
}

/* CurWeapon: 2 = weapon, 3 = bullets in the clip. A smaller clip than a moment ago = a shot was fired. */
public ev_curweapon(id)
{
	if (!owns_any(id) || !is_user_alive(id))
		return;

	new weapon = read_data(2), clip = read_data(3);
	if (g_Tracer && weapon == g_LastWeapon[id] && clip >= 0 && clip < g_LastClip[id])
		draw_tracer(id);
	g_LastWeapon[id] = weapon;
	g_LastClip[id] = clip;
}

draw_tracer(id)
{
	/* both kinds owned: the colours alternate shot by shot */
	new kind = K_FIRE;
	if ((g_Has[K_FIRE] & (1 << (id & 31))) && (g_Has[K_FROST] & (1 << (id & 31))))
	{
		g_Alt[id] = !g_Alt[id];
		kind = g_Alt[id] ? K_FIRE : K_FROST;
	}
	else if (g_Has[K_FROST] & (1 << (id & 31)))
		kind = K_FROST;

	zpru_fx_tracer(id, g_Sprite, g_KindColor[kind][0], g_KindColor[kind][1], g_KindColor[kind][2], g_TracerWidth, 2);
}

/* ------------------------------------------------------------------ the hits */

public fw_TakeDamage_Post(victim, inflictor, attacker, Float:damage, damagebits)
{
	if (attacker < 1 || attacker > g_MaxPlayers || victim == attacker || inflictor != attacker)
		return;
	if (!owns_any(attacker) || !(damagebits & DMG_BULLET))
		return;
	if (!is_user_alive(victim) || !zp_core_is_zombie(victim) || zp_core_is_zombie(attacker))
		return;
	if (g_SpareNemesis && g_NemesisLib && zp_class_nemesis_get(victim))
		return;

	if ((g_Has[K_FIRE] & (1 << (attacker & 31))) && g_LibOk[K_FIRE] && random_float(0.0, 1.0) <= g_Chance[K_FIRE])
		ignite(victim);
	if ((g_Has[K_FROST] & (1 << (attacker & 31))) && g_LibOk[K_FROST] && random_float(0.0, 1.0) <= g_Chance[K_FROST])
		freeze(victim);
}

ignite(victim)
{
	zp_grenade_fire_set(victim, true);
	remove_task(victim + TASK_UNFIRE);
	set_task(g_Duration[K_FIRE], "task_unfire", victim + TASK_UNFIRE);
	hit_effect(victim, K_FIRE);
}

freeze(victim)
{
	new Float:now = get_gametime();
	if (now < g_NoFrostUntil[victim])
		return;

	zp_grenade_frost_set(victim, true);
	remove_task(victim + TASK_UNFROST);
	set_task(g_Duration[K_FROST], "task_unfrost", victim + TASK_UNFROST);
	g_NoFrostUntil[victim] = now + g_Duration[K_FROST] + g_RefreezeGap;
	hit_effect(victim, K_FROST);
}

public task_unfire(taskid)
{
	new id = taskid - TASK_UNFIRE;
	if (is_user_alive(id) && g_LibOk[K_FIRE])
		zp_grenade_fire_set(id, false);
}

public task_unfrost(taskid)
{
	new id = taskid - TASK_UNFROST;
	if (is_user_alive(id) && g_LibOk[K_FROST])
		zp_grenade_frost_set(id, false);
}

/* a small flash (and a ring for frost) where the bullet landed, on top of ZP's own effect */
hit_effect(victim, kind)
{
	if (!g_HitFx)
		return;
	new origin[3];
	get_user_origin(victim, origin);
	zpru_fx_flash(origin, g_KindColor[kind][0], g_KindColor[kind][1], g_KindColor[kind][2], 25, 4, 30);
	if (kind == K_FROST)
		zpru_fx_ring(origin, g_Sprite, g_KindColor[kind][0], g_KindColor[kind][1], g_KindColor[kind][2], 60, 4, 8, 160);
	else
		zpru_fx_sparks(origin);
}

/* ------------------------------------------------------------------ cleanup */

/* the bullets last one life: a new round, a respawn or an infection ends them */
clear_player(id)
{
	g_Has[K_FIRE] &= ~(1 << (id & 31));
	g_Has[K_FROST] &= ~(1 << (id & 31));
	g_LastWeapon[id] = 0;
	g_LastClip[id] = 0;
	g_NoFrostUntil[id] = 0.0;
	remove_task(id + TASK_UNFIRE);
	remove_task(id + TASK_UNFROST);
}

public ev_new_round()
{
	new id;
	for (id = 1; id <= g_MaxPlayers; id++)
		clear_player(id);
}

public zp_fw_core_spawn_post(id)
{
	g_Has[K_FIRE] &= ~(1 << (id & 31));
	g_Has[K_FROST] &= ~(1 << (id & 31));
}

public zp_fw_core_infect_post(id, attacker)
{
	g_Has[K_FIRE] &= ~(1 << (id & 31));
	g_Has[K_FROST] &= ~(1 << (id & 31));
}

public client_disconnected(id)
{
	clear_player(id);
}

/* a short hint in the low-centre HUD zone */
hint(id, const key[])
{
	zpru_hud_set(ZPRU_ZONE_LOW_CENTRE, ZPRU_COLOR_HUMAN, 3.0);
	show_hudmessage(id, "%L", id, key);
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_ITEM_BULLETS_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_ITEM_BULLETS_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new arg[8], k;
	read_argv(1, arg, charsmax(arg));

	/* both kinds for the admin, to see the tracers and shoot a zombie */
	if (equali(arg, "give") && id >= 1 && id <= g_MaxPlayers)
	{
		g_Has[K_FIRE] |= (1 << (id & 31));
		g_Has[K_FROST] |= (1 << (id & 31));
		hint(id, "ZPRU_ITEM_BULLETS_H_BOTH");
		return PLUGIN_HANDLED;
	}

	new yn[24], yn2[24];
	console_print(id, "%L", id, "ZPRU_ITEM_BULLETS_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_ITEM_BULLETS_T_JSON", yn);
	for (k = 0; k < KINDS; k++)
	{
		yesno(id, g_Enabled[k], yn, charsmax(yn));
		yesno(id, g_LibOk[k], yn2, charsmax(yn2));
		console_print(id, "%L", id, "ZPRU_ITEM_BULLETS_T_ITEM", g_Key[k], g_ItemName[k], g_ItemId[k], g_Cost[k], yn);
		console_print(id, "%L", id, "ZPRU_ITEM_BULLETS_T_LIB", g_LibName[k], yn2, g_Duration[k], g_Chance[k]);
	}
	yesno(id, g_NemesisLib, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_ITEM_BULLETS_T_RULES", g_RefreezeGap, g_SpareNemesis ? 1 : 0, yn);
	yesno(id, bool:(g_Sprite != 0), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_ITEM_BULLETS_T_FX", g_SpriteName, yn);
	console_print(id, "%L", id, "ZPRU_ITEM_BULLETS_T_HELP");
	return PLUGIN_HANDLED;
}
