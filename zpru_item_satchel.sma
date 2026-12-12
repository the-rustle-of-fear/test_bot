/*
 * ZPRU Item: Satchel Charge
 * A ZP extra item for humans. Plant a charge on the floor, walk away, and set it off by remote: every zombie in
 * the blast takes heavy damage that fades with distance, and is thrown back. A charge is a small blinking red
 * glow (no model); the blast is drawn with rings, a flash, sparks and a camera shake. One command or key
 * combination plants, one detonates every charge you planted.
 *   Plant: hold E and press right click  or  zpru_satchel_plant
 *   Detonate: hold E and press R          or  zpru_satchel_boom
 * Config : configs/zpru_custom/item_satchel.json
 * Lang   : data/lang/zpru_custom/zpru_item_satchel.txt
 * Test   : zpru_test_item_satchel  (status) | zpru_test_item_satchel give   (gives you charges to try)
 * Load order: after zpru_core, zp50_core and zp50_items.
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

#define PLUGIN_ID	"item_satchel"
#define TASK_FRAME	100

/* marks our charges in an entity field the game does not use */
const CHARGE_MAGIC = 61616;

/* cosmetic timing only (not balance): blink speed of the planted charges */
const Float:BLINK_INTERVAL = 0.5;

/* ---- config (defaults are used when item_satchel.json or a key is missing) ---- */
new g_ItemName[32] = "Satchel Charge";
new g_Cost = 15, g_PerBuy = 1, g_MaxCarried = 3, g_MaxPlanted = 3;
new Float:g_Damage = 1000.0, Float:g_Radius = 300.0, Float:g_Knockback = 400.0, Float:g_Lifetime = 120.0;
new Float:g_Distance = 40.0, Float:g_DotScale = 0.5;
new bool:g_UseKeys = true, bool:g_OnDeath = true, bool:g_Shake = true;
new g_ExplodeSound[64] = "weapons/c4_explode1.wav";
new g_Color[3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new bool:g_CfgOk;

/* ---- state ---- */
new g_ItemId = ZP_INVALID_ITEM;
new g_Sprite, g_MaxPlayers;
new g_Carried[33];
new bool:g_BlinkOn;
new Array:g_Charges;

public plugin_precache()
{
	register_plugin("ZPRU Item: Satchel Charge", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);
	g_MaxPlayers = get_maxplayers();
	g_Charges = ArrayCreate(1);
	zpru_ui_color(ZPRU_COLOR_WARNING, g_Color[0], g_Color[1], g_Color[2]);

	load_config();

	if (g_SpriteName[0] && file_exists(g_SpriteName))
		g_Sprite = precache_model(g_SpriteName);
	if (g_ExplodeSound[0])
	{
		new path[80];
		formatex(path, charsmax(path), "sound/%s", g_ExplodeSound);
		if (file_exists(path))
			precache_sound(g_ExplodeSound);
		else
			g_ExplodeSound[0] = 0;
	}

	g_ItemId = zp_items_register(g_ItemName, g_Cost);
}

public plugin_init()
{
	RegisterHam(Ham_Killed, "player", "fw_Killed_Post", 1);
	RegisterHamBots(Ham_Killed, "fw_Killed_Post", 1);
	register_forward(FM_PlayerPreThink, "fw_PreThink");
	register_event("HLTV", "ev_new_round", "a", "1=0", "2=0");
	register_clcmd("zpru_satchel_plant", "clcmd_plant");
	register_clcmd("zpru_satchel_boom", "clcmd_boom");

	set_task(BLINK_INTERVAL, "task_frame", TASK_FRAME, _, _, "b");
	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_ITEM_SATCHEL_LOG_NOCONF", "item_satchel.json");
		return;
	}
	g_CfgOk = true;
	zpru_cfg_str(j, "item_name", g_ItemName, charsmax(g_ItemName));
	zpru_cfg_int(j, "cost", g_Cost);
	zpru_cfg_int(j, "charges_per_purchase", g_PerBuy);
	zpru_cfg_int(j, "max_carried", g_MaxCarried);
	zpru_cfg_int(j, "max_planted", g_MaxPlanted);
	zpru_cfg_float(j, "damage", g_Damage);
	zpru_cfg_float(j, "radius", g_Radius);
	zpru_cfg_float(j, "knockback", g_Knockback);
	zpru_cfg_float(j, "lifetime", g_Lifetime);
	zpru_cfg_float(j, "distance", g_Distance);
	zpru_cfg_float(j, "dot_scale", g_DotScale);
	zpru_cfg_bool(j, "use_keys", g_UseKeys);
	zpru_cfg_bool(j, "detonate_on_death", g_OnDeath);
	zpru_cfg_bool(j, "shake", g_Shake);
	zpru_cfg_str(j, "explode_sound", g_ExplodeSound, charsmax(g_ExplodeSound));
	zpru_cfg_str(j, "sprite", g_SpriteName, charsmax(g_SpriteName));

	new cname[16];
	zpru_cfg_str(j, "color", cname, charsmax(cname));
	zpru_color_by_name(cname, g_Color[0], g_Color[1], g_Color[2]);
	json_free(j);

	g_Cost = max(g_Cost, 0);
	g_PerBuy = max(g_PerBuy, 1);
	g_MaxCarried = max(g_MaxCarried, g_PerBuy);
	g_MaxPlanted = clamp(g_MaxPlanted, 1, 16);
	if (g_Damage < 1.0)
		g_Damage = 1.0;
	g_Radius = floatclamp(g_Radius, 50.0, 1500.0);
	g_Knockback = floatclamp(g_Knockback, 0.0, 2000.0);
	if (g_Lifetime < 5.0)
		g_Lifetime = 5.0;
	g_Distance = floatclamp(g_Distance, 20.0, 150.0);
	g_DotScale = floatclamp(g_DotScale, 0.1, 3.0);
}

/* --------------------------------------------------------------- ZP item */

public zp_fw_items_select_pre(id, itemid, ignorecost)
{
	if (itemid != g_ItemId)
		return ZP_ITEM_AVAILABLE;

	/* a human item; greyed out when he already carries the maximum */
	if (zp_core_is_zombie(id))
		return ZP_ITEM_DONT_SHOW;
	if (g_Carried[id] + g_PerBuy > g_MaxCarried)
		return ZP_ITEM_NOT_AVAILABLE;
	return ZP_ITEM_AVAILABLE;
}

public zp_fw_items_select_post(id, itemid, ignorecost)
{
	if (itemid != g_ItemId)
		return;
	g_Carried[id] += g_PerBuy;
	hint(id, "ZPRU_ITEM_SATCHEL_H_BOUGHT", g_Carried[id]);
}

/* ------------------------------------------------------------------ input */

/* hold E and tap right click = plant, hold E and tap R = detonate (so E, R and right click stay free on their own) */
public fw_PreThink(id)
{
	if (!g_UseKeys || !is_user_alive(id))
		return FMRES_IGNORED;

	new buttons = pev(id, pev_button);
	if (!(buttons & IN_USE))
		return FMRES_IGNORED;

	new pressed = buttons & ~pev(id, pev_oldbuttons);
	if (pressed & IN_ATTACK2)
		plant(id);
	else if (pressed & IN_RELOAD)
		detonate_all(id);
	return FMRES_IGNORED;
}

public clcmd_plant(id)
{
	if (is_user_alive(id))
		plant(id);
	return PLUGIN_HANDLED;
}

public clcmd_boom(id)
{
	if (is_user_alive(id))
		detonate_all(id);
	return PLUGIN_HANDLED;
}

/* ---------------------------------------------------------------- charges */

count_planted(id)
{
	new i, n, ent;
	for (i = 0; i < ArraySize(g_Charges); i++)
	{
		ent = ArrayGetCell(g_Charges, i);
		if (pev_valid(ent) && pev(ent, pev_owner) == id)
			n++;
	}
	return n;
}

plant(id)
{
	if (zp_core_is_zombie(id))
	{
		hint(id, "ZPRU_ITEM_SATCHEL_H_HUMAN", 0);
		return;
	}
	if (g_Carried[id] < 1)
	{
		hint(id, "ZPRU_ITEM_SATCHEL_H_EMPTY", 0);
		return;
	}
	if (count_planted(id) >= g_MaxPlanted)
	{
		hint(id, "ZPRU_ITEM_SATCHEL_H_LIMIT", count_planted(id));
		return;
	}
	if (!(pev(id, pev_flags) & FL_ONGROUND))
	{
		hint(id, "ZPRU_ITEM_SATCHEL_H_GROUND", count_planted(id));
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
		hint(id, "ZPRU_ITEM_SATCHEL_H_ROOM", count_planted(id));
		return;
	}
	get_tr2(0, TR_vecEndPos, end);
	spot[2] = end[2] + 4.0;
	if (engfunc(EngFunc_PointContents, spot) != CONTENTS_EMPTY)
	{
		hint(id, "ZPRU_ITEM_SATCHEL_H_ROOM", count_planted(id));
		return;
	}

	if (!create_charge(id, spot))
		return;

	g_Carried[id]--;
	new origin[3];
	FVecIVec(spot, origin);
	zpru_fx_ring(origin, g_Sprite, g_Color[0], g_Color[1], g_Color[2], 50, 4, 8, 160);
	hint(id, "ZPRU_ITEM_SATCHEL_H_PLANTED", count_planted(id));
}

/* a charge is a small glowing dot: a sprite entity with no collision */
create_charge(owner, const Float:spot[3])
{
	new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"));
	if (!pev_valid(ent))
		return 0;

	new Float:color[3];
	color[0] = float(g_Color[0]);
	color[1] = float(g_Color[1]);
	color[2] = float(g_Color[2]);

	set_pev(ent, pev_classname, "zpru_satchel");
	if (g_SpriteName[0] && g_Sprite)
		engfunc(EngFunc_SetModel, ent, g_SpriteName);
	set_pev(ent, pev_movetype, MOVETYPE_NONE);
	set_pev(ent, pev_solid, SOLID_NOT);
	set_pev(ent, pev_owner, owner);
	set_pev(ent, pev_iuser4, CHARGE_MAGIC);
	set_pev(ent, pev_fuser1, get_gametime() + g_Lifetime);
	set_pev(ent, pev_rendermode, kRenderGlow);
	set_pev(ent, pev_renderfx, kRenderFxNoDissipation);
	set_pev(ent, pev_rendercolor, color);
	set_pev(ent, pev_renderamt, 255.0);
	set_pev(ent, pev_scale, g_DotScale);
	engfunc(EngFunc_SetOrigin, ent, spot);

	ArrayPushCell(g_Charges, ent);
	return ent;
}

bool:is_charge(ent)
{
	return (pev_valid(ent) && pev(ent, pev_iuser4) == CHARGE_MAGIC);
}

remove_charge(ent)
{
	new i;
	for (i = 0; i < ArraySize(g_Charges); i++)
	{
		if (ArrayGetCell(g_Charges, i) == ent)
		{
			ArrayDeleteItem(g_Charges, i);
			break;
		}
	}
	if (pev_valid(ent))
		engfunc(EngFunc_RemoveEntity, ent);
}

/* sets off every charge this player planted */
detonate_all(id)
{
	new i, ent, bool:any;
	for (i = ArraySize(g_Charges) - 1; i >= 0; i--)
	{
		ent = ArrayGetCell(g_Charges, i);
		if (is_charge(ent) && pev(ent, pev_owner) == id)
		{
			explode(ent, id);
			any = true;
		}
	}
	if (!any && is_user_connected(id))
		hint(id, "ZPRU_ITEM_SATCHEL_H_NONE", 0);
}

/* ------------------------------------------------------------------- blast */

explode(ent, owner)
{
	new Float:origin[3], iorigin[3];
	pev(ent, pev_origin, origin);
	FVecIVec(origin, iorigin);
	origin[2] += 10.0;

	/* the blast: rings, a big flash, sparks and a sound; the camera shakes for everybody near */
	zpru_fx_ring(iorigin, g_Sprite, g_Color[0], g_Color[1], g_Color[2], floatround(g_Radius), 8, 26, 200);
	zpru_fx_ring(iorigin, g_Sprite, g_Color[0], g_Color[1], g_Color[2], floatround(g_Radius * 0.6), 6, 18, 200);
	zpru_fx_flash(iorigin, g_Color[0], g_Color[1], g_Color[2], 80, 14, 12);
	zpru_fx_sparks(iorigin);
	if (g_ExplodeSound[0])
		engfunc(EngFunc_EmitAmbientSound, 0, origin, g_ExplodeSound, 1.0, ATTN_NORM, 0, PITCH_NORM);

	new id, Float:vorigin[3], Float:dist, Float:frac, Float:power, Float:vel[3], Float:dir[3], Float:len, i;
	new attacker = (owner >= 1 && owner <= g_MaxPlayers && is_user_connected(owner)) ? owner : 0;
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_alive(id))
			continue;
		pev(id, pev_origin, vorigin);
		dist = get_distance_f(origin, vorigin);

		if (g_Shake && dist <= g_Radius * 2.0)
			zpru_fx_shake(id, 10.0 * (1.0 - dist / (g_Radius * 2.0)) + 2.0, 1.0, 3.0);

		/* only zombies are hurt, and only with a clear line to the charge */
		if (!zp_core_is_zombie(id) || dist > g_Radius)
			continue;
		engfunc(EngFunc_TraceLine, origin, vorigin, IGNORE_MONSTERS, ent, 0);
		get_tr2(0, TR_flFraction, frac);
		if (frac < 1.0)
			continue;

		power = 1.0 - dist / g_Radius;
		ExecuteHamB(Ham_TakeDamage, id, ent, attacker, g_Damage * power, DMG_BLAST);

		/* and thrown away from the charge */
		if (g_Knockback > 0.0 && is_user_alive(id))
		{
			for (i = 0; i < 3; i++)
				dir[i] = vorigin[i] - origin[i];
			len = floatsqroot(dir[0] * dir[0] + dir[1] * dir[1] + dir[2] * dir[2]);
			if (len > 1.0)
			{
				pev(id, pev_velocity, vel);
				for (i = 0; i < 3; i++)
					vel[i] += dir[i] / len * g_Knockback * power;
				vel[2] += 150.0 * power;
				set_pev(id, pev_velocity, vel);
			}
		}
	}

	remove_charge(ent);
}

/* ---------------------------------------------------------------- upkeep */

/* every half second: the charges blink, and charges that ran out of time fizzle away */
public task_frame()
{
	g_BlinkOn = !g_BlinkOn;
	new i, ent, Float:now = get_gametime(), Float:expiry, Float:origin[3], iorigin[3];
	for (i = ArraySize(g_Charges) - 1; i >= 0; i--)
	{
		ent = ArrayGetCell(g_Charges, i);
		if (!is_charge(ent))
		{
			ArrayDeleteItem(g_Charges, i);
			continue;
		}
		pev(ent, pev_fuser1, expiry);
		if (now >= expiry)
		{
			pev(ent, pev_origin, origin);
			FVecIVec(origin, iorigin);
			zpru_fx_sparks(iorigin);
			remove_charge(ent);
			continue;
		}
		set_pev(ent, pev_renderamt, g_BlinkOn ? 255.0 : 70.0);
	}
}

/* a human who dies can set off his charges one last time (or they are simply removed) */
public fw_Killed_Post(victim, attacker, shouldgib)
{
	if (g_Carried[victim] < 1 && count_planted(victim) < 1)
		return;

	g_Carried[victim] = 0;
	if (g_OnDeath)
		detonate_all(victim);
	else
		drop_charges(victim);
}

/* removes every planted charge of a player, without a blast */
drop_charges(id)
{
	new i, ent;
	for (i = ArraySize(g_Charges) - 1; i >= 0; i--)
	{
		ent = ArrayGetCell(g_Charges, i);
		if (is_charge(ent) && pev(ent, pev_owner) == id)
			remove_charge(ent);
	}
}

/* an infected owner loses his charges, quietly */
public zp_fw_core_infect_post(id, attacker)
{
	g_Carried[id] = 0;
	drop_charges(id);
}

/* charges and stock belong to one round */
public ev_new_round()
{
	new i;
	for (i = ArraySize(g_Charges) - 1; i >= 0; i--)
		remove_charge(ArrayGetCell(g_Charges, i));
	arrayset(g_Carried, 0, sizeof g_Carried);
}

public client_disconnected(id)
{
	g_Carried[id] = 0;
	drop_charges(id);
}

/* small hint in the low-centre HUD zone; every key takes one %d (a count) */
hint(id, const key[], count)
{
	zpru_hud_set(ZPRU_ZONE_LOW_CENTRE, ZPRU_COLOR_HUMAN, 3.0);
	show_hudmessage(id, "%L", id, key, count);
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_ITEM_SATCHEL_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_ITEM_SATCHEL_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new arg[8];
	read_argv(1, arg, charsmax(arg));

	/* give the admin charges, to try planting without buying */
	if (equali(arg, "give") && id >= 1 && id <= g_MaxPlayers)
	{
		g_Carried[id] = g_MaxCarried;
		hint(id, "ZPRU_ITEM_SATCHEL_H_BOUGHT", g_Carried[id]);
		return PLUGIN_HANDLED;
	}

	new yn[24];
	console_print(id, "%L", id, "ZPRU_ITEM_SATCHEL_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_ITEM_SATCHEL_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_ITEM_SATCHEL_T_ITEM", g_ItemName, g_ItemId, g_Cost, g_PerBuy);
	console_print(id, "%L", id, "ZPRU_ITEM_SATCHEL_T_LIMITS", g_MaxCarried, g_MaxPlanted, g_Lifetime);
	console_print(id, "%L", id, "ZPRU_ITEM_SATCHEL_T_BLAST", g_Damage, g_Radius, g_Knockback);
	yesno(id, bool:(g_Sprite != 0), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_ITEM_SATCHEL_T_FX", g_SpriteName, yn);
	console_print(id, "%L", id, "ZPRU_ITEM_SATCHEL_T_NOW", ArraySize(g_Charges), g_Carried[id]);
	console_print(id, "%L", id, "ZPRU_ITEM_SATCHEL_T_HELP");
	return PLUGIN_HANDLED;
}
