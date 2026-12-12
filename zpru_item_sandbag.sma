/*
 * ZPRU Item: Sandbag (energy barricade)
 * A ZP extra item for humans. Each purchase gives a few barricades. Crouch + E (or the console command
 * zpru_sandbag_place) puts a solid wall in front of you. Only zombies can damage it, and it breaks.
 * The wall has NO model of its own: it is an invisible solid block drawn as a glowing frame with beams, so it
 * costs no files and almost no resources. Walls vanish at round end, and are capped per player and in total.
 * Config : configs/zpru_custom/item_sandbag.json
 * Lang   : data/lang/zpru_custom/zpru_item_sandbag.txt
 * Test   : zpru_test_item_sandbag  (status) | zpru_test_item_sandbag give   (gives you bags to try it)
 * Load order: after zpru_core, zp50_core and zp50_items.
 */
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <hamsandwich>
#include <zp50_core>
#include <zp50_items>
#include <zpru_fx>
#include <zpru>

#define PLUGIN_ID	"item_sandbag"
#define TASK_FRAME	100

/* marks our blocks in an entity field the game does not use */
const SANDBAG_MAGIC = 81818;
new const g_ClassName[] = "zpru_sandbag";

/* cosmetic timing only (not balance): how often the glowing frame is redrawn (beam life is a bit longer) */
const Float:FRAME_INTERVAL = 1.0;

/* ---- config (defaults are used when item_sandbag.json or a key is missing) ---- */
new g_ItemName[32] = "Sandbag";
new g_Cost = 6, g_BagsPerBuy = 2, g_MaxCarried = 4, g_MaxPerPlayer = 3, g_MaxTotal = 12;
new bool:g_UseKey = true, bool:g_RequireDuck = true;
new Float:g_Distance = 64.0, Float:g_Width = 96.0, Float:g_Depth = 16.0, Float:g_Height = 64.0;
new Float:g_Health = 400.0, Float:g_Lifetime = 90.0;
new g_Color[3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new g_ModelName[64] = "models/w_backpack.mdl";
new bool:g_CfgOk;

/* ---- state ---- */
new g_ItemId = ZP_INVALID_ITEM;
new g_Sprite, g_MaxPlayers;
new g_Carried[33];
new Array:g_Walls;

public plugin_precache()
{
	register_plugin("ZPRU Item: Sandbag", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);
	g_MaxPlayers = get_maxplayers();
	g_Walls = ArrayCreate(1);
	zpru_ui_color(ZPRU_COLOR_HUMAN, g_Color[0], g_Color[1], g_Color[2]);

	load_config();

	if (g_SpriteName[0] && file_exists(g_SpriteName))
		g_Sprite = precache_model(g_SpriteName);
	if (g_ModelName[0])
	{
		if (file_exists(g_ModelName))
			precache_model(g_ModelName);
		else
			g_ModelName[0] = 0;
	}

	g_ItemId = zp_items_register(g_ItemName, g_Cost);
}

public plugin_init()
{
	RegisterHam(Ham_TakeDamage, "info_target", "fw_WallDamage");
	register_forward(FM_PlayerPreThink, "fw_PreThink");
	register_event("HLTV", "ev_new_round", "a", "1=0", "2=0");
	register_clcmd("zpru_sandbag_place", "clcmd_place");

	set_task(FRAME_INTERVAL, "task_frame", TASK_FRAME, _, _, "b");
	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_ITEM_SANDBAG_LOG_NOCONF", "item_sandbag.json");
		return;
	}
	g_CfgOk = true;
	zpru_cfg_str(j, "item_name", g_ItemName, charsmax(g_ItemName));
	zpru_cfg_int(j, "cost", g_Cost);
	zpru_cfg_int(j, "bags_per_purchase", g_BagsPerBuy);
	zpru_cfg_int(j, "max_carried", g_MaxCarried);
	zpru_cfg_int(j, "max_per_player", g_MaxPerPlayer);
	zpru_cfg_int(j, "max_total", g_MaxTotal);
	zpru_cfg_bool(j, "place_with_use", g_UseKey);
	zpru_cfg_bool(j, "require_duck", g_RequireDuck);
	zpru_cfg_float(j, "distance", g_Distance);
	zpru_cfg_float(j, "width", g_Width);
	zpru_cfg_float(j, "depth", g_Depth);
	zpru_cfg_float(j, "height", g_Height);
	zpru_cfg_float(j, "health", g_Health);
	zpru_cfg_float(j, "lifetime", g_Lifetime);
	zpru_cfg_str(j, "sprite", g_SpriteName, charsmax(g_SpriteName));
	zpru_cfg_str(j, "model", g_ModelName, charsmax(g_ModelName));

	new cname[16];
	zpru_cfg_str(j, "color", cname, charsmax(cname));
	zpru_color_by_name(cname, g_Color[0], g_Color[1], g_Color[2]);
	json_free(j);

	g_Cost = max(g_Cost, 0);
	g_BagsPerBuy = max(g_BagsPerBuy, 1);
	g_MaxCarried = max(g_MaxCarried, g_BagsPerBuy);
	g_MaxPerPlayer = max(g_MaxPerPlayer, 1);
	g_MaxTotal = clamp(g_MaxTotal, 1, 64);
	g_Distance = floatclamp(g_Distance, 32.0, 200.0);
	g_Width = floatclamp(g_Width, 32.0, 300.0);
	g_Depth = floatclamp(g_Depth, 8.0, 64.0);
	g_Height = floatclamp(g_Height, 32.0, 200.0);
	if (g_Health < 1.0)
		g_Health = 1.0;
	if (g_Lifetime < 5.0)
		g_Lifetime = 5.0;
}

/* --------------------------------------------------------------- ZP item */

public zp_fw_items_select_pre(id, itemid, ignorecost)
{
	if (itemid != g_ItemId)
		return ZP_ITEM_AVAILABLE;

	/* a human item; hidden from zombies, greyed out when his bag stock is full */
	if (zp_core_is_zombie(id))
		return ZP_ITEM_DONT_SHOW;
	if (g_Carried[id] + g_BagsPerBuy > g_MaxCarried)
		return ZP_ITEM_NOT_AVAILABLE;
	return ZP_ITEM_AVAILABLE;
}

public zp_fw_items_select_post(id, itemid, ignorecost)
{
	if (itemid != g_ItemId)
		return;
	g_Carried[id] += g_BagsPerBuy;
	show_hint(id, "ZPRU_ITEM_SANDBAG_H_BOUGHT", g_Carried[id]);
}

/* ----------------------------------------------------------------- placing */

/* crouch + E puts a wall down (crouching keeps normal use of doors and buttons free) */
public fw_PreThink(id)
{
	if (!g_UseKey || !is_user_alive(id) || g_Carried[id] < 1)
		return FMRES_IGNORED;

	new buttons = pev(id, pev_button);
	if ((buttons & IN_USE) && !(pev(id, pev_oldbuttons) & IN_USE))
	{
		if (!g_RequireDuck || (buttons & IN_DUCK))
			place(id);
	}
	return FMRES_IGNORED;
}

public clcmd_place(id)
{
	if (is_user_alive(id))
		place(id);
	return PLUGIN_HANDLED;
}

count_owned(id)
{
	new i, n, ent;
	for (i = 0; i < ArraySize(g_Walls); i++)
	{
		ent = ArrayGetCell(g_Walls, i);
		if (pev_valid(ent) && pev(ent, pev_owner) == id)
			n++;
	}
	return n;
}

place(id)
{
	if (zp_core_is_zombie(id))
	{
		show_hint(id, "ZPRU_ITEM_SANDBAG_H_HUMAN", 0);
		return;
	}
	if (g_Carried[id] < 1)
	{
		show_hint(id, "ZPRU_ITEM_SANDBAG_H_EMPTY", 0);
		return;
	}
	if (ArraySize(g_Walls) >= g_MaxTotal || count_owned(id) >= g_MaxPerPlayer)
	{
		show_hint(id, "ZPRU_ITEM_SANDBAG_H_LIMIT", g_Carried[id]);
		return;
	}
	if (!(pev(id, pev_flags) & FL_ONGROUND))
	{
		show_hint(id, "ZPRU_ITEM_SANDBAG_H_GROUND", g_Carried[id]);
		return;
	}

	/* spot: in front of him, standing on the floor; the wall faces him along the nearest map axis */
	new Float:me[3], Float:ang[3], Float:fwd[3], Float:spot[3], Float:end[3], Float:frac;
	pev(id, pev_origin, me);
	pev(id, pev_v_angle, ang);
	ang[0] = 0.0;
	angle_vector(ang, ANGLEVECTOR_FORWARD, fwd);
	spot[0] = me[0] + fwd[0] * g_Distance;
	spot[1] = me[1] + fwd[1] * g_Distance;
	spot[2] = me[2];

	/* floor height under the spot */
	end[0] = spot[0];
	end[1] = spot[1];
	end[2] = spot[2] - 80.0;
	engfunc(EngFunc_TraceLine, spot, end, IGNORE_MONSTERS, id, 0);
	get_tr2(0, TR_flFraction, frac);
	if (frac >= 1.0)
	{
		show_hint(id, "ZPRU_ITEM_SANDBAG_H_ROOM", g_Carried[id]);
		return;
	}
	get_tr2(0, TR_vecEndPos, end);
	spot[2] = end[2];

	/* wide along Y when he looks mostly along X, otherwise wide along X */
	new Float:sx = g_Depth, Float:sy = g_Width;
	if (floatabs(fwd[0]) < floatabs(fwd[1]))
	{
		sx = g_Width;
		sy = g_Depth;
	}

	new Float:mins[3], Float:maxs[3];
	mins[0] = -sx / 2.0;
	mins[1] = -sy / 2.0;
	mins[2] = 0.0;
	maxs[0] = sx / 2.0;
	maxs[1] = sy / 2.0;
	maxs[2] = g_Height;

	if (!room_free(spot, mins, maxs))
	{
		show_hint(id, "ZPRU_ITEM_SANDBAG_H_ROOM", g_Carried[id]);
		return;
	}

	new ent = create_wall(id, spot, mins, maxs);
	if (!ent)
		return;

	g_Carried[id]--;
	new origin[3];
	FVecIVec(spot, origin);
	zpru_fx_ring(origin, g_Sprite, g_Color[0], g_Color[1], g_Color[2], 90, 5, 10);
	zpru_fx_flash(origin, g_Color[0], g_Color[1], g_Color[2], 30, 6, 25);
	show_hint(id, "ZPRU_ITEM_SANDBAG_H_PLACED", g_Carried[id]);
}

/* the block must not be inside the map and must not trap a player */
bool:room_free(const Float:spot[3], const Float:mins[3], const Float:maxs[3])
{
	new Float:p[3], i, k;
	for (i = 0; i < 5; i++)
	{
		p[0] = spot[0];
		p[1] = spot[1];
		p[2] = spot[2] + g_Height * 0.5;
		if (i > 0)
		{
			p[0] += (i & 1) ? maxs[0] : mins[0];
			p[1] += (i & 2) ? maxs[1] : mins[1];
			p[2] = spot[2] + g_Height - 2.0;
		}
		if (engfunc(EngFunc_PointContents, p) != CONTENTS_EMPTY)
			return false;
	}

	new Float:pmin[3], Float:pmax[3], bool:overlap;
	for (k = 1; k <= g_MaxPlayers; k++)
	{
		if (!is_user_alive(k))
			continue;
		pev(k, pev_absmin, pmin);
		pev(k, pev_absmax, pmax);
		overlap = true;
		for (i = 0; i < 3; i++)
		{
			if (pmax[i] < spot[i] + mins[i] - 2.0 || pmin[i] > spot[i] + maxs[i] + 2.0)
				overlap = false;
		}
		if (overlap)
			return false;
	}
	return true;
}

create_wall(owner, const Float:spot[3], const Float:mins[3], const Float:maxs[3])
{
	new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"));
	if (!pev_valid(ent))
		return 0;

	set_pev(ent, pev_classname, g_ClassName);
	if (g_ModelName[0])
		engfunc(EngFunc_SetModel, ent, g_ModelName);
	set_pev(ent, pev_movetype, MOVETYPE_NONE);
	set_pev(ent, pev_solid, SOLID_BBOX);
	set_pev(ent, pev_takedamage, DAMAGE_YES);
	set_pev(ent, pev_health, g_Health);
	set_pev(ent, pev_owner, owner);
	set_pev(ent, pev_iuser4, SANDBAG_MAGIC);
	set_pev(ent, pev_fuser1, get_gametime() + g_Lifetime);
	/* invisible: the glowing frame is drawn by code */
	set_pev(ent, pev_rendermode, kRenderTransAlpha);
	set_pev(ent, pev_renderamt, 0.0);
	engfunc(EngFunc_SetSize, ent, mins, maxs);
	engfunc(EngFunc_SetOrigin, ent, spot);

	ArrayPushCell(g_Walls, ent);
	return ent;
}

/* ------------------------------------------------------------------ damage */

bool:is_wall(ent)
{
	return (pev_valid(ent) && pev(ent, pev_iuser4) == SANDBAG_MAGIC);
}

/* only zombies hurt a wall; every hit shows a few sparks, and it breaks at zero health */
public fw_WallDamage(ent, inflictor, attacker, Float:damage, damagebits)
{
	if (!is_wall(ent))
		return HAM_IGNORED;
	if (attacker < 1 || attacker > g_MaxPlayers || !zp_core_is_zombie(attacker))
		return HAM_SUPERCEDE;

	new Float:hp, Float:c[3], origin[3];
	pev(ent, pev_health, hp);
	hp -= damage;
	get_wall_center(ent, c);
	FVecIVec(c, origin);

	if (hp <= 0.0)
		destroy_wall(ent, true);
	else
	{
		set_pev(ent, pev_health, hp);
		zpru_fx_sparks(origin);
	}
	return HAM_SUPERCEDE;
}

get_wall_center(ent, Float:c[3])
{
	new Float:lo[3], Float:hi[3];
	pev(ent, pev_absmin, lo);
	pev(ent, pev_absmax, hi);
	c[0] = (lo[0] + hi[0]) * 0.5;
	c[1] = (lo[1] + hi[1]) * 0.5;
	c[2] = (lo[2] + hi[2]) * 0.5;
}

destroy_wall(ent, bool:effects)
{
	if (effects)
	{
		new Float:c[3], origin[3];
		get_wall_center(ent, c);
		FVecIVec(c, origin);
		zpru_fx_ring(origin, g_Sprite, g_Color[0], g_Color[1], g_Color[2], 110, 6, 14);
		zpru_fx_sparks(origin);
		zpru_fx_flash(origin, g_Color[0], g_Color[1], g_Color[2], 35, 8, 20);
	}

	new i;
	for (i = 0; i < ArraySize(g_Walls); i++)
	{
		if (ArrayGetCell(g_Walls, i) == ent)
		{
			ArrayDeleteItem(g_Walls, i);
			break;
		}
	}
	if (pev_valid(ent))
		engfunc(EngFunc_RemoveEntity, ent);
}

/* ----------------------------------------------------------------- visuals */

/* once a second: the glowing frame of every wall, and the end of walls that ran out of time */
public task_frame()
{
	new i, ent, Float:now = get_gametime(), Float:expiry;
	for (i = ArraySize(g_Walls) - 1; i >= 0; i--)
	{
		ent = ArrayGetCell(g_Walls, i);
		if (!is_wall(ent))
		{
			ArrayDeleteItem(g_Walls, i);
			continue;
		}
		pev(ent, pev_fuser1, expiry);
		if (now >= expiry)
		{
			destroy_wall(ent, true);
			continue;
		}
		draw_frame(ent);
	}
}

/* a holographic frame: four posts, a top line and a middle line along the wide side */
draw_frame(ent)
{
	if (!g_Sprite)
		return;

	new Float:lo[3], Float:hi[3];
	pev(ent, pev_absmin, lo);
	pev(ent, pev_absmax, hi);

	new axis = (hi[0] - lo[0] > hi[1] - lo[1]) ? 0 : 1;
	new other = 1 - axis;
	new Float:mid = (lo[other] + hi[other]) * 0.5;

	new a[3], b[3], p, Float:t, Float:pos;
	for (p = 0; p < 4; p++)
	{
		t = float(p) / 3.0;
		pos = lo[axis] + (hi[axis] - lo[axis]) * t;
		a[axis] = floatround(pos);
		b[axis] = a[axis];
		a[other] = floatround(mid);
		b[other] = a[other];
		a[2] = floatround(lo[2]);
		b[2] = floatround(hi[2]);
		zpru_fx_beam(a, b, g_Sprite, g_Color[0], g_Color[1], g_Color[2], 5, 0, 11, 150);
	}
	for (p = 0; p < 2; p++)
	{
		a[axis] = floatround(lo[axis]);
		b[axis] = floatround(hi[axis]);
		a[other] = floatround(mid);
		b[other] = a[other];
		a[2] = floatround(p ? (lo[2] + hi[2]) * 0.5 : hi[2]);
		b[2] = a[2];
		zpru_fx_beam(a, b, g_Sprite, g_Color[0], g_Color[1], g_Color[2], 5, 0, 11, 150);
	}
}

/* ------------------------------------------------------------------ rounds */

/* walls and bags belong to one round */
public ev_new_round()
{
	new i;
	for (i = ArraySize(g_Walls) - 1; i >= 0; i--)
		destroy_wall(ArrayGetCell(g_Walls, i), false);
	arrayset(g_Carried, 0, sizeof g_Carried);
}

public zp_fw_core_infect_post(id, attacker)
{
	g_Carried[id] = 0;
}

public client_disconnected(id)
{
	g_Carried[id] = 0;
}

/* small hint in the low-centre HUD zone; every key takes one %d (bags left) */
show_hint(id, const key[], count)
{
	zpru_hud_set(ZPRU_ZONE_LOW_CENTRE, ZPRU_COLOR_HUMAN, 2.5);
	show_hudmessage(id, "%L", id, key, count);
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_ITEM_SANDBAG_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_ITEM_SANDBAG_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new arg[8];
	read_argv(1, arg, charsmax(arg));

	/* give the admin bags, to try placing without buying */
	if (equali(arg, "give") && id >= 1 && id <= g_MaxPlayers)
	{
		g_Carried[id] = g_MaxCarried;
		show_hint(id, "ZPRU_ITEM_SANDBAG_H_BOUGHT", g_Carried[id]);
		return PLUGIN_HANDLED;
	}

	new yn[24];
	console_print(id, "%L", id, "ZPRU_ITEM_SANDBAG_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_ITEM_SANDBAG_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_ITEM_SANDBAG_T_ITEM", g_ItemName, g_ItemId, g_Cost, g_BagsPerBuy);
	console_print(id, "%L", id, "ZPRU_ITEM_SANDBAG_T_LIMITS", g_MaxCarried, g_MaxPerPlayer, g_MaxTotal);
	console_print(id, "%L", id, "ZPRU_ITEM_SANDBAG_T_WALL", g_Width, g_Depth, g_Height, g_Health, g_Lifetime);
	yesno(id, bool:(g_Sprite != 0), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_ITEM_SANDBAG_T_FX", g_SpriteName, yn);
	console_print(id, "%L", id, "ZPRU_ITEM_SANDBAG_T_NOW", ArraySize(g_Walls), g_Carried[id]);
	console_print(id, "%L", id, "ZPRU_ITEM_SANDBAG_T_HELP");
	return PLUGIN_HANDLED;
}
