/*
 * ZPRU Item: Sentry Gun
 * A ZP extra item for humans. Press T (the spray key, or the command zpru_sentry_place) to build a turret in
 * front of you. After a short build time it watches for zombies, locks on, and fires tracer shots that hurt
 * them. The owner can upgrade it twice with ammo packs (T again next to it, or zpru_sentry_upgrade): each
 * level is sturdier, hits harder and reacts faster, and glows in a different palette colour.
 * The turret has NO model: it is an invisible solid block with a glowing core, a frame and tracers drawn by
 * code with one stock sprite, so it costs no files. Zombies can destroy it. Sentries last one round.
 * Config : configs/zpru_custom/item_sentry.json
 * Lang   : data/lang/zpru_custom/zpru_item_sentry.txt
 * Test   : zpru_test_item_sentry  (status) | zpru_test_item_sentry give   (gives you a kit to try)
 * Load order: after zpru_core, zp50_core, zp50_items and zp50_ammopacks.
 */
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <hamsandwich>
#include <zp50_core>
#include <zp50_items>
#include <zp50_ammopacks>
#include <zpru_fx>
#include <zpru>

#define PLUGIN_ID	"item_sentry"
#define TASK_THINK	100
#define LEVELS		3

/* marks our turrets in an entity field the game does not use */
const SENTRY_MAGIC = 71818;

/* the spray key sends this impulse */
const IMPULSE_SPRAY = 201;

/* cosmetic timings only (not balance) */
const Float:THINK_INTERVAL = 0.1;
const Float:FRAME_INTERVAL = 1.0;
const Float:PING_INTERVAL = 3.0;

/* entity fields: level, active-at time, next search, next shot, next frame redraw, next ping */
#define LEVEL_OF(%1)	pev(%1, pev_iuser3)

/* ---- config (defaults are used when item_sentry.json or a key is missing) ---- */
new g_ItemName[32] = "Sentry Gun";
new g_Cost = 27, g_KitsPerBuy = 1, g_MaxCarried = 2, g_MaxPerPlayer = 2, g_MaxTotal = 8;
new g_UpgradeCost[LEVELS] = { 0, 20, 30 };
new bool:g_UseSpray = true;
new Float:g_BuildTime = 2.0, Float:g_Range = 700.0, Float:g_UpgradeRange = 90.0, Float:g_Distance = 64.0;
new g_LvHealth[LEVELS] = { 550, 1100, 2200 };
new g_LvDamage[LEVELS] = { 50, 100, 170 };
new Float:g_LvHit[LEVELS] = { 0.5, 0.65, 0.75 };
new Float:g_LvFire[LEVELS] = { 0.3, 0.25, 0.2 };
new Float:g_LvSearch[LEVELS] = { 1.0, 0.6, 0.3 };
new g_LvColor[LEVELS][3];
new g_ExplodeSound[64] = "weapons/sg_explode.wav";
new g_FireSound[64];
new g_SpriteName[64] = "sprites/ledglow.spr";
new bool:g_CfgOk;

/* ---- state ---- */
new g_ItemId = ZP_INVALID_ITEM;
new g_Sprite, g_MaxPlayers;
new g_Kits[33];
new Array:g_Sentries;
new Float:g_NextFrame, Float:g_NextPing;

public plugin_precache()
{
	register_plugin("ZPRU Item: Sentry Gun", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);
	g_MaxPlayers = get_maxplayers();
	g_Sentries = ArrayCreate(1);
	zpru_ui_color(ZPRU_COLOR_HUMAN, g_LvColor[0][0], g_LvColor[0][1], g_LvColor[0][2]);
	zpru_ui_color(ZPRU_COLOR_REWARD, g_LvColor[1][0], g_LvColor[1][1], g_LvColor[1][2]);
	zpru_ui_color(ZPRU_COLOR_WARNING, g_LvColor[2][0], g_LvColor[2][1], g_LvColor[2][2]);

	load_config();

	if (g_SpriteName[0] && file_exists(g_SpriteName))
		g_Sprite = precache_model(g_SpriteName);
	precache_optional(g_ExplodeSound);
	precache_optional(g_FireSound);

	g_ItemId = zp_items_register(g_ItemName, g_Cost);
}

/* precaches a sound only when the file exists; otherwise the name is cleared */
precache_optional(sound[])
{
	if (!sound[0])
		return;
	new path[96];
	formatex(path, charsmax(path), "sound/%s", sound);
	if (file_exists(path))
		precache_sound(sound);
	else
		sound[0] = 0;
}

public plugin_init()
{
	RegisterHam(Ham_TakeDamage, "info_target", "fw_SentryDamage");
	register_forward(FM_PlayerPreThink, "fw_PreThink");
	register_event("HLTV", "ev_new_round", "a", "1=0", "2=0");
	register_clcmd("zpru_sentry_place", "clcmd_place");
	register_clcmd("zpru_sentry_upgrade", "clcmd_upgrade");

	set_task(THINK_INTERVAL, "task_think", TASK_THINK, _, _, "b");
	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_ITEM_SENTRY_LOG_NOCONF", "item_sentry.json");
		return;
	}
	g_CfgOk = true;
	zpru_cfg_str(j, "item_name", g_ItemName, charsmax(g_ItemName));
	zpru_cfg_int(j, "cost", g_Cost);
	zpru_cfg_int(j, "kits_per_purchase", g_KitsPerBuy);
	zpru_cfg_int(j, "max_carried", g_MaxCarried);
	zpru_cfg_int(j, "max_per_player", g_MaxPerPlayer);
	zpru_cfg_int(j, "max_total", g_MaxTotal);
	zpru_cfg_int(j, "upgrade_cost_2", g_UpgradeCost[1]);
	zpru_cfg_int(j, "upgrade_cost_3", g_UpgradeCost[2]);
	zpru_cfg_bool(j, "use_spray_key", g_UseSpray);
	zpru_cfg_float(j, "build_time", g_BuildTime);
	zpru_cfg_float(j, "range", g_Range);
	zpru_cfg_float(j, "upgrade_range", g_UpgradeRange);
	zpru_cfg_float(j, "distance", g_Distance);
	zpru_cfg_str(j, "explode_sound", g_ExplodeSound, charsmax(g_ExplodeSound));
	zpru_cfg_str(j, "fire_sound", g_FireSound, charsmax(g_FireSound));
	zpru_cfg_str(j, "sprite", g_SpriteName, charsmax(g_SpriteName));

	new lv, key[32], cname[16];
	for (lv = 0; lv < LEVELS; lv++)
	{
		formatex(key, charsmax(key), "level%d.health", lv + 1);
		zpru_cfg_int(j, key, g_LvHealth[lv]);
		formatex(key, charsmax(key), "level%d.damage", lv + 1);
		zpru_cfg_int(j, key, g_LvDamage[lv]);
		formatex(key, charsmax(key), "level%d.hit_chance", lv + 1);
		zpru_cfg_float(j, key, g_LvHit[lv]);
		formatex(key, charsmax(key), "level%d.fire_interval", lv + 1);
		zpru_cfg_float(j, key, g_LvFire[lv]);
		formatex(key, charsmax(key), "level%d.search_interval", lv + 1);
		zpru_cfg_float(j, key, g_LvSearch[lv]);
		formatex(key, charsmax(key), "level%d.color", lv + 1);
		cname[0] = 0;
		zpru_cfg_str(j, key, cname, charsmax(cname));
		zpru_color_by_name(cname, g_LvColor[lv][0], g_LvColor[lv][1], g_LvColor[lv][2]);

		g_LvHealth[lv] = max(g_LvHealth[lv], 10);
		g_LvDamage[lv] = max(g_LvDamage[lv], 1);
		g_LvHit[lv] = floatclamp(g_LvHit[lv], 0.0, 1.0);
		g_LvFire[lv] = floatclamp(g_LvFire[lv], 0.1, 5.0);
		g_LvSearch[lv] = floatclamp(g_LvSearch[lv], 0.1, 10.0);
	}
	json_free(j);

	g_Cost = max(g_Cost, 0);
	g_KitsPerBuy = max(g_KitsPerBuy, 1);
	g_MaxCarried = max(g_MaxCarried, g_KitsPerBuy);
	g_MaxPerPlayer = max(g_MaxPerPlayer, 1);
	g_MaxTotal = clamp(g_MaxTotal, 1, 32);
	g_UpgradeCost[1] = max(g_UpgradeCost[1], 0);
	g_UpgradeCost[2] = max(g_UpgradeCost[2], 0);
	g_BuildTime = floatclamp(g_BuildTime, 0.0, 30.0);
	g_Range = floatclamp(g_Range, 100.0, 3000.0);
	g_UpgradeRange = floatclamp(g_UpgradeRange, 40.0, 300.0);
	g_Distance = floatclamp(g_Distance, 40.0, 200.0);
}

/* --------------------------------------------------------------- ZP item */

public zp_fw_items_select_pre(id, itemid, ignorecost)
{
	if (itemid != g_ItemId)
		return ZP_ITEM_AVAILABLE;

	/* a human item; greyed out when he already carries the maximum */
	if (zp_core_is_zombie(id))
		return ZP_ITEM_DONT_SHOW;
	if (g_Kits[id] + g_KitsPerBuy > g_MaxCarried)
		return ZP_ITEM_NOT_AVAILABLE;
	return ZP_ITEM_AVAILABLE;
}

public zp_fw_items_select_post(id, itemid, ignorecost)
{
	if (itemid != g_ItemId)
		return;
	g_Kits[id] += g_KitsPerBuy;
	hint(id, "ZPRU_ITEM_SENTRY_H_BOUGHT", g_Kits[id]);
}

/* ------------------------------------------------------------------ input */

/* T (spray) builds a sentry, or upgrades the one you stand next to; the spray itself is cancelled */
public fw_PreThink(id)
{
	if (!g_UseSpray || !is_user_alive(id) || pev(id, pev_impulse) != IMPULSE_SPRAY)
		return FMRES_IGNORED;

	set_pev(id, pev_impulse, 0);
	if (nearest_own(id, g_UpgradeRange))
		upgrade(id);
	else
		build(id);
	return FMRES_IGNORED;
}

public clcmd_place(id)
{
	if (is_user_alive(id))
		build(id);
	return PLUGIN_HANDLED;
}

public clcmd_upgrade(id)
{
	if (is_user_alive(id))
		upgrade(id);
	return PLUGIN_HANDLED;
}

/* ---------------------------------------------------------------- building */

bool:is_sentry(ent)
{
	return (pev_valid(ent) && pev(ent, pev_iuser4) == SENTRY_MAGIC);
}

count_owned(id)
{
	new i, n, ent;
	for (i = 0; i < ArraySize(g_Sentries); i++)
	{
		ent = ArrayGetCell(g_Sentries, i);
		if (is_sentry(ent) && pev(ent, pev_owner) == id)
			n++;
	}
	return n;
}

/* his sentry nearest to him inside "range", or 0 */
nearest_own(id, Float:range)
{
	new Float:me[3], Float:o[3], Float:best = range, Float:d, found, i, ent;
	pev(id, pev_origin, me);
	for (i = 0; i < ArraySize(g_Sentries); i++)
	{
		ent = ArrayGetCell(g_Sentries, i);
		if (!is_sentry(ent) || pev(ent, pev_owner) != id)
			continue;
		pev(ent, pev_origin, o);
		d = get_distance_f(me, o);
		if (d <= best)
		{
			best = d;
			found = ent;
		}
	}
	return found;
}

build(id)
{
	if (zp_core_is_zombie(id))
	{
		hint(id, "ZPRU_ITEM_SENTRY_H_HUMAN", 0);
		return;
	}
	if (g_Kits[id] < 1)
	{
		hint(id, "ZPRU_ITEM_SENTRY_H_NOKIT", 0);
		return;
	}
	if (ArraySize(g_Sentries) >= g_MaxTotal || count_owned(id) >= g_MaxPerPlayer)
	{
		hint(id, "ZPRU_ITEM_SENTRY_H_LIMIT", count_owned(id));
		return;
	}
	if (!(pev(id, pev_flags) & FL_ONGROUND))
	{
		hint(id, "ZPRU_ITEM_SENTRY_H_GROUND", g_Kits[id]);
		return;
	}

	/* the spot: in front of him, on the floor */
	new Float:me[3], Float:ang[3], Float:fwd[3], Float:spot[3], Float:end[3], Float:frac;
	pev(id, pev_origin, me);
	pev(id, pev_v_angle, ang);
	ang[0] = 0.0;
	angle_vector(ang, ANGLEVECTOR_FORWARD, fwd);
	spot[0] = me[0] + fwd[0] * g_Distance;
	spot[1] = me[1] + fwd[1] * g_Distance;
	spot[2] = me[2];
	end[0] = spot[0];
	end[1] = spot[1];
	end[2] = spot[2] - 80.0;
	engfunc(EngFunc_TraceLine, spot, end, IGNORE_MONSTERS, id, 0);
	get_tr2(0, TR_flFraction, frac);
	if (frac >= 1.0)
	{
		hint(id, "ZPRU_ITEM_SENTRY_H_ROOM", g_Kits[id]);
		return;
	}
	get_tr2(0, TR_vecEndPos, end);
	spot[2] = end[2];

	if (!room_free(spot))
	{
		hint(id, "ZPRU_ITEM_SENTRY_H_ROOM", g_Kits[id]);
		return;
	}
	if (!create_sentry(id, spot))
		return;

	g_Kits[id]--;
	new origin[3];
	FVecIVec(spot, origin);
	zpru_fx_ring(origin, g_Sprite, g_LvColor[0][0], g_LvColor[0][1], g_LvColor[0][2], 70, 8, 10);
	hint(id, "ZPRU_ITEM_SENTRY_H_PLACED", floatround(g_BuildTime, floatround_ceil));
}

/* the 28-unit-high block must be inside free space and must not trap anybody */
bool:room_free(const Float:spot[3])
{
	new Float:p[3], i, k, Float:pmin[3], Float:pmax[3];
	for (i = 0; i < 5; i++)
	{
		p[0] = spot[0] + ((i & 1) ? 12.0 : -12.0) * (i > 0 ? 1.0 : 0.0);
		p[1] = spot[1] + ((i & 2) ? 12.0 : -12.0) * (i > 0 ? 1.0 : 0.0);
		p[2] = spot[2] + (i > 0 ? 26.0 : 14.0);
		if (engfunc(EngFunc_PointContents, p) != CONTENTS_EMPTY)
			return false;
	}
	for (k = 1; k <= g_MaxPlayers; k++)
	{
		if (!is_user_alive(k))
			continue;
		pev(k, pev_absmin, pmin);
		pev(k, pev_absmax, pmax);
		if (pmax[0] >= spot[0] - 14.0 && pmin[0] <= spot[0] + 14.0 && pmax[1] >= spot[1] - 14.0
			&& pmin[1] <= spot[1] + 14.0 && pmax[2] >= spot[2] && pmin[2] <= spot[2] + 28.0)
			return false;
	}
	return true;
}

create_sentry(owner, const Float:spot[3])
{
	new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"));
	if (!pev_valid(ent))
		return 0;

	new Float:mins[3] = { -12.0, -12.0, 0.0 }, Float:maxs[3] = { 12.0, 12.0, 28.0 };
	new Float:color[3], Float:now = get_gametime();

	set_pev(ent, pev_classname, "zpru_sentry");
	if (g_SpriteName[0] && g_Sprite)
		engfunc(EngFunc_SetModel, ent, g_SpriteName);
	set_pev(ent, pev_movetype, MOVETYPE_NONE);
	set_pev(ent, pev_solid, SOLID_BBOX);
	set_pev(ent, pev_takedamage, DAMAGE_YES);
	set_pev(ent, pev_owner, owner);
	set_pev(ent, pev_iuser3, 0);
	set_pev(ent, pev_iuser4, SENTRY_MAGIC);
	set_pev(ent, pev_euser1, 0);				/* current target */
	set_pev(ent, pev_fuser1, now + g_BuildTime);		/* active from */
	set_pev(ent, pev_fuser2, 0.0);				/* next search */
	set_pev(ent, pev_fuser3, 0.0);				/* next shot */
	set_pev(ent, pev_health, float(g_LvHealth[0]));
	color[0] = float(g_LvColor[0][0]);
	color[1] = float(g_LvColor[0][1]);
	color[2] = float(g_LvColor[0][2]);
	set_pev(ent, pev_rendermode, kRenderGlow);
	set_pev(ent, pev_renderfx, kRenderFxNoDissipation);
	set_pev(ent, pev_rendercolor, color);
	set_pev(ent, pev_renderamt, 90.0);
	set_pev(ent, pev_scale, 0.5);
	engfunc(EngFunc_SetSize, ent, mins, maxs);
	engfunc(EngFunc_SetOrigin, ent, spot);

	ArrayPushCell(g_Sentries, ent);
	return ent;
}

/* ------------------------------------------------------------------ upgrade */

upgrade(id)
{
	new ent = nearest_own(id, g_UpgradeRange);
	if (!ent)
	{
		hint(id, "ZPRU_ITEM_SENTRY_H_NONE", 0);
		return;
	}
	new lv = LEVEL_OF(ent);
	if (lv >= LEVELS - 1)
	{
		hint(id, "ZPRU_ITEM_SENTRY_H_MAXLEVEL", 0);
		return;
	}
	new cost = g_UpgradeCost[lv + 1];
	if (zp_ammopacks_get(id) < cost)
	{
		hint(id, "ZPRU_ITEM_SENTRY_H_NOMONEY", cost);
		return;
	}
	zp_ammopacks_set(id, zp_ammopacks_get(id) - cost);

	lv++;
	set_pev(ent, pev_iuser3, lv);
	set_pev(ent, pev_health, float(g_LvHealth[lv]));
	apply_look(ent);

	new Float:o[3], origin[3];
	pev(ent, pev_origin, o);
	FVecIVec(o, origin);
	zpru_fx_ring(origin, g_Sprite, g_LvColor[lv][0], g_LvColor[lv][1], g_LvColor[lv][2], 90, 6, 12);
	zpru_fx_flash(origin, g_LvColor[lv][0], g_LvColor[lv][1], g_LvColor[lv][2], 30, 6, 25);
	hint(id, "ZPRU_ITEM_SENTRY_H_UPGRADED", lv + 1);
}

/* the glow colour and size show the level (and a dim core while it is still being built) */
apply_look(ent)
{
	new lv = LEVEL_OF(ent), Float:color[3];
	color[0] = float(g_LvColor[lv][0]);
	color[1] = float(g_LvColor[lv][1]);
	color[2] = float(g_LvColor[lv][2]);
	set_pev(ent, pev_rendercolor, color);
	set_pev(ent, pev_scale, 0.5 + 0.2 * float(lv));
}

/* ------------------------------------------------------------------- shooting */

/* ten times a second: finish building, find and hold targets, shoot, and once in a while redraw the frame */
public task_think()
{
	new n = ArraySize(g_Sentries);
	if (!n)
		return;

	new Float:now = get_gametime(), bool:frame = false, bool:ping = false, i, ent;
	if (now >= g_NextFrame)
	{
		g_NextFrame = now + FRAME_INTERVAL;
		frame = true;
	}
	if (now >= g_NextPing)
	{
		g_NextPing = now + PING_INTERVAL;
		ping = true;
	}

	for (i = n - 1; i >= 0; i--)
	{
		ent = ArrayGetCell(g_Sentries, i);
		if (!is_sentry(ent))
		{
			ArrayDeleteItem(g_Sentries, i);
			continue;
		}
		think(ent, now, frame, ping);
	}
}

think(ent, Float:now, bool:frame, bool:ping)
{
	new Float:active;
	pev(ent, pev_fuser1, active);

	/* still building: a dim core, nothing else */
	if (now < active)
	{
		if (frame)
			draw_frame(ent);
		return;
	}
	set_pev(ent, pev_renderamt, 220.0);

	new Float:head[3], lv = LEVEL_OF(ent);
	pev(ent, pev_origin, head);
	head[2] += 30.0;

	/* keep the current target while it is alive, a zombie, in range and in sight */
	new target = pev(ent, pev_euser1);
	if (target && !valid_target(ent, target, head))
		target = 0;

	if (!target)
	{
		set_pev(ent, pev_euser1, 0);
		new Float:search;
		pev(ent, pev_fuser2, search);
		if (now >= search)
		{
			set_pev(ent, pev_fuser2, now + g_LvSearch[lv]);
			target = find_target(ent, head);
			set_pev(ent, pev_euser1, target);
		}
	}

	if (target)
	{
		new Float:nextshot;
		pev(ent, pev_fuser3, nextshot);
		if (now >= nextshot)
		{
			set_pev(ent, pev_fuser3, now + g_LvFire[lv]);
			shoot(ent, target, head, lv);
		}
	}
	else if (ping)
	{
		/* idle: a soft ring now and then shows it is awake */
		new origin[3];
		FVecIVec(head, origin);
		zpru_fx_ring(origin, g_Sprite, g_LvColor[lv][0], g_LvColor[lv][1], g_LvColor[lv][2], 40, 8, 5, 110);
	}

	if (frame)
		draw_frame(ent);
}

/* alive zombie, inside the range, with a clear line from the turret head */
bool:valid_target(ent, target, const Float:head[3])
{
	if (target < 1 || target > g_MaxPlayers || !is_user_alive(target) || !zp_core_is_zombie(target))
		return false;
	new Float:t[3], Float:frac;
	pev(target, pev_origin, t);
	if (get_distance_f(head, t) > g_Range)
		return false;
	engfunc(EngFunc_TraceLine, head, t, IGNORE_MONSTERS, ent, 0);
	get_tr2(0, TR_flFraction, frac);
	return (frac >= 1.0);
}

/* the nearest zombie it can see */
find_target(ent, const Float:head[3])
{
	new id, best, Float:bestd = g_Range + 1.0, Float:t[3], Float:d;
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_alive(id) || !zp_core_is_zombie(id))
			continue;
		pev(id, pev_origin, t);
		d = get_distance_f(head, t);
		if (d < bestd && valid_target(ent, id, head))
		{
			bestd = d;
			best = id;
		}
	}
	return best;
}

/* one shot: a tracer always, damage only when it hits */
shoot(ent, target, const Float:head[3], lv)
{
	new Float:t[3], from[3], to[3], owner = pev(ent, pev_owner);
	pev(target, pev_origin, t);
	new bool:hit = (random_float(0.0, 1.0) <= g_LvHit[lv]);
	if (!hit)
	{
		t[0] += random_float(-40.0, 40.0);
		t[1] += random_float(-40.0, 40.0);
	}
	FVecIVec(head, from);
	FVecIVec(t, to);
	zpru_fx_beam(from, to, g_Sprite, g_LvColor[lv][0], g_LvColor[lv][1], g_LvColor[lv][2], 3, 0, 1, 230);
	if (g_FireSound[0])
		engfunc(EngFunc_EmitAmbientSound, 0, head, g_FireSound, 0.6, ATTN_NORM, 0, PITCH_NORM);

	if (hit)
	{
		new attacker = (owner >= 1 && owner <= g_MaxPlayers && is_user_connected(owner)) ? owner : 0;
		ExecuteHamB(Ham_TakeDamage, target, ent, attacker, float(g_LvDamage[lv]), DMG_BULLET);
		zpru_fx_sparks(to);
	}
}

/* a small tower: four posts and a top square (the glowing core is the entity itself) */
draw_frame(ent)
{
	if (!g_Sprite)
		return;
	new Float:lo[3], Float:hi[3], lv = LEVEL_OF(ent);
	pev(ent, pev_absmin, lo);
	pev(ent, pev_absmax, hi);

	new a[3], b[3], c, x, y, z0 = floatround(lo[2]), z1 = floatround(hi[2]);
	for (c = 0; c < 4; c++)
	{
		x = floatround((c & 1) ? hi[0] : lo[0]);
		y = floatround((c & 2) ? hi[1] : lo[1]);
		a[0] = x; a[1] = y; a[2] = z0;
		b[0] = x; b[1] = y; b[2] = z1;
		zpru_fx_beam(a, b, g_Sprite, g_LvColor[lv][0], g_LvColor[lv][1], g_LvColor[lv][2], 3, 0, 11, 130);
	}
	/* top square: two opposite corners joined along both axes */
	a[2] = z1; b[2] = z1;
	a[0] = floatround(lo[0]); a[1] = floatround(lo[1]); b[0] = floatround(hi[0]); b[1] = a[1];
	zpru_fx_beam(a, b, g_Sprite, g_LvColor[lv][0], g_LvColor[lv][1], g_LvColor[lv][2], 3, 0, 11, 130);
	a[0] = floatround(hi[0]); a[1] = floatround(lo[1]); b[0] = a[0]; b[1] = floatround(hi[1]);
	zpru_fx_beam(a, b, g_Sprite, g_LvColor[lv][0], g_LvColor[lv][1], g_LvColor[lv][2], 3, 0, 11, 130);
}

/* ------------------------------------------------------------------ damage */

/* only zombies hurt a sentry; it breaks at zero health */
public fw_SentryDamage(ent, inflictor, attacker, Float:damage, damagebits)
{
	if (!is_sentry(ent))
		return HAM_IGNORED;
	if (attacker < 1 || attacker > g_MaxPlayers || !zp_core_is_zombie(attacker))
		return HAM_SUPERCEDE;

	new Float:hp;
	pev(ent, pev_health, hp);
	hp -= damage;
	if (hp <= 0.0)
		destroy(ent, true);
	else
	{
		set_pev(ent, pev_health, hp);
		new Float:o[3], origin[3];
		pev(ent, pev_origin, o);
		o[2] += 14.0;
		FVecIVec(o, origin);
		zpru_fx_sparks(origin);
	}
	return HAM_SUPERCEDE;
}

destroy(ent, bool:effects)
{
	if (effects && pev_valid(ent))
	{
		new Float:o[3], origin[3], lv = LEVEL_OF(ent), owner = pev(ent, pev_owner);
		pev(ent, pev_origin, o);
		FVecIVec(o, origin);
		origin[2] += 14;
		zpru_fx_ring(origin, g_Sprite, g_LvColor[lv][0], g_LvColor[lv][1], g_LvColor[lv][2], 120, 7, 16, 200);
		zpru_fx_sparks(origin);
		zpru_fx_flash(origin, g_LvColor[lv][0], g_LvColor[lv][1], g_LvColor[lv][2], 40, 9, 18);
		if (g_ExplodeSound[0])
			engfunc(EngFunc_EmitAmbientSound, 0, o, g_ExplodeSound, 1.0, ATTN_NORM, 0, PITCH_NORM);
		if (owner >= 1 && owner <= g_MaxPlayers && is_user_connected(owner))
			hint(owner, "ZPRU_ITEM_SENTRY_H_DESTROYED", 0);
	}

	new i;
	for (i = 0; i < ArraySize(g_Sentries); i++)
	{
		if (ArrayGetCell(g_Sentries, i) == ent)
		{
			ArrayDeleteItem(g_Sentries, i);
			break;
		}
	}
	if (pev_valid(ent))
		engfunc(EngFunc_RemoveEntity, ent);
}

/* ------------------------------------------------------------------ rounds */

/* sentries and kits belong to one round */
public ev_new_round()
{
	new i;
	for (i = ArraySize(g_Sentries) - 1; i >= 0; i--)
		destroy(ArrayGetCell(g_Sentries, i), false);
	arrayset(g_Kits, 0, sizeof g_Kits);
}

public zp_fw_core_infect_post(id, attacker)
{
	g_Kits[id] = 0;
}

public client_disconnected(id)
{
	g_Kits[id] = 0;
}

/* small hint in the low-centre HUD zone; every key takes one %d */
hint(id, const key[], count)
{
	zpru_hud_set(ZPRU_ZONE_LOW_CENTRE, ZPRU_COLOR_HUMAN, 3.0);
	show_hudmessage(id, "%L", id, key, count);
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_ITEM_SENTRY_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_ITEM_SENTRY_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new arg[8];
	read_argv(1, arg, charsmax(arg));

	/* give the admin a kit, to try building without buying */
	if (equali(arg, "give") && id >= 1 && id <= g_MaxPlayers)
	{
		g_Kits[id] = g_MaxCarried;
		hint(id, "ZPRU_ITEM_SENTRY_H_BOUGHT", g_Kits[id]);
		return PLUGIN_HANDLED;
	}

	new yn[24], lv;
	console_print(id, "%L", id, "ZPRU_ITEM_SENTRY_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_ITEM_SENTRY_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_ITEM_SENTRY_T_ITEM", g_ItemName, g_ItemId, g_Cost, g_KitsPerBuy);
	console_print(id, "%L", id, "ZPRU_ITEM_SENTRY_T_LIMITS", g_MaxCarried, g_MaxPerPlayer, g_MaxTotal);
	console_print(id, "%L", id, "ZPRU_ITEM_SENTRY_T_RANGE", g_Range, g_BuildTime, g_UpgradeCost[1], g_UpgradeCost[2]);
	for (lv = 0; lv < LEVELS; lv++)
		console_print(id, "%L", id, "ZPRU_ITEM_SENTRY_T_LEVEL", lv + 1, g_LvHealth[lv], g_LvDamage[lv], g_LvHit[lv], g_LvFire[lv]);
	yesno(id, bool:(g_Sprite != 0), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_ITEM_SENTRY_T_FX", g_SpriteName, yn);
	console_print(id, "%L", id, "ZPRU_ITEM_SENTRY_T_NOW", ArraySize(g_Sentries), g_Kits[id]);
	console_print(id, "%L", id, "ZPRU_ITEM_SENTRY_T_HELP");
	return PLUGIN_HANDLED;
}
