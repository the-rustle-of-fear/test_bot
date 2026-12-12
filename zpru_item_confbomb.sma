/*
 * ZPRU Item: Confused Bomb (for zombies)
 * A ZP extra item for ZOMBIES, thrown from the smoke-grenade slot. Humans caught in the blast are confused for
 * a while: their screen is misted, their view is shaken, and they see ZOMBIES wearing a human model, so they
 * cannot tell who is who. A small ring above their head tells everyone they are confused.
 * Everything is drawn by code and reuses ONE stock sprite and a stock player model: no custom files.
 * Config : configs/zpru_custom/item_confbomb.json
 * Lang   : data/lang/zpru_custom/zpru_item_confbomb.txt
 * Test   : zpru_test_item_confbomb  (status) | zpru_test_item_confbomb me   (confuses you, to see the effect)
 * Load order: after zpru_core, zp50_core and zp50_items.
 */
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <hamsandwich>
#include <cs_weap_restrict_api>
#include <zp50_core>
#include <zp50_items>
#include <zpru_fx>
#include <zpru>

#define PLUGIN_ID	"item_confbomb"
#define TASK_CONFUSE	100
#define TASK_END	200

/* marks our grenades in an entity field the game does not use */
const BOMB_MAGIC = 91919;
new const g_SmokeModel[] = "models/w_smokegrenade.mdl";

/* cosmetic timings only (not balance) */
const Float:FADE_REFRESH = 4.0;
const Float:MARKER_GAP = 0.6;

/* ---- config (defaults are used when item_confbomb.json or a key is missing) ---- */
new g_ItemName[32] = "Confused Bomb";
new g_Cost = 10;
new Float:g_Radius = 200.0, Float:g_Duration = 15.0, Float:g_Fuse = 1.5;
new bool:g_ExplodeOnTouch = true, bool:g_ZombiesAsHumans = true, bool:g_Markers = true;
new Float:g_ViewShake = 5.0, Float:g_ShakeInterval = 0.4;
new g_TintAlpha = 90;
new g_HumanModelName[32] = "leet";
new g_ExplodeSound[64] = "weapons/sg_explode.wav";
new g_Color[3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new bool:g_CfgOk;

/* ---- state ---- */
new g_ItemId = ZP_INVALID_ITEM;
new g_Sprite, g_HumanModelIdx, g_MaxPlayers;
new g_Has;			/* zombies holding the bomb */
new g_Confused;			/* confused humans (bit per player) */
new Float:g_FadeUntil[33], Float:g_MarkerAt[33];

public plugin_precache()
{
	register_plugin("ZPRU Item: Confused Bomb", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);
	g_MaxPlayers = get_maxplayers();
	zpru_ui_color(ZPRU_COLOR_NEUTRAL, g_Color[0], g_Color[1], g_Color[2]);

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
	if (g_HumanModelName[0])
	{
		new mpath[96];
		formatex(mpath, charsmax(mpath), "models/player/%s/%s.mdl", g_HumanModelName, g_HumanModelName);
		if (file_exists(mpath))
			g_HumanModelIdx = precache_model(mpath);
	}

	g_ItemId = zp_items_register(g_ItemName, g_Cost);
}

public plugin_init()
{
	RegisterHam(Ham_Think, "grenade", "fw_GrenadeThink");
	RegisterHam(Ham_Touch, "grenade", "fw_GrenadeTouch");
	register_forward(FM_SetModel, "fw_SetModel");
	register_forward(FM_AddToFullPack, "fw_AddToFullPack_Post", 1);
	register_event("HLTV", "ev_new_round", "a", "1=0", "2=0");

	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_ITEM_CONFBOMB_LOG_NOCONF", "item_confbomb.json");
		return;
	}
	g_CfgOk = true;
	zpru_cfg_str(j, "item_name", g_ItemName, charsmax(g_ItemName));
	zpru_cfg_int(j, "cost", g_Cost);
	zpru_cfg_float(j, "radius", g_Radius);
	zpru_cfg_float(j, "duration", g_Duration);
	zpru_cfg_float(j, "fuse", g_Fuse);
	zpru_cfg_bool(j, "explode_on_touch", g_ExplodeOnTouch);
	zpru_cfg_bool(j, "zombies_as_humans", g_ZombiesAsHumans);
	zpru_cfg_bool(j, "markers", g_Markers);
	zpru_cfg_float(j, "view_shake", g_ViewShake);
	zpru_cfg_float(j, "shake_interval", g_ShakeInterval);
	zpru_cfg_int(j, "tint_alpha", g_TintAlpha);
	zpru_cfg_str(j, "human_model", g_HumanModelName, charsmax(g_HumanModelName));
	zpru_cfg_str(j, "explode_sound", g_ExplodeSound, charsmax(g_ExplodeSound));
	zpru_cfg_str(j, "sprite", g_SpriteName, charsmax(g_SpriteName));

	new cname[16];
	zpru_cfg_str(j, "color", cname, charsmax(cname));
	zpru_color_by_name(cname, g_Color[0], g_Color[1], g_Color[2]);
	json_free(j);

	g_Cost = max(g_Cost, 0);
	g_Radius = floatclamp(g_Radius, 50.0, 1500.0);
	g_Duration = floatclamp(g_Duration, 1.0, 120.0);
	g_Fuse = floatclamp(g_Fuse, 0.3, 5.0);
	g_ViewShake = floatclamp(g_ViewShake, 0.0, 30.0);
	g_ShakeInterval = floatclamp(g_ShakeInterval, 0.1, 2.0);
	g_TintAlpha = clamp(g_TintAlpha, 0, 255);
}

/* --------------------------------------------------------------- ZP item */

public zp_fw_items_select_pre(id, itemid, ignorecost)
{
	if (itemid != g_ItemId)
		return ZP_ITEM_AVAILABLE;

	/* a zombie item; only one bomb at a time */
	if (!zp_core_is_zombie(id))
		return ZP_ITEM_DONT_SHOW;
	if (g_Has & (1 << (id & 31)))
		return ZP_ITEM_NOT_AVAILABLE;
	return ZP_ITEM_AVAILABLE;
}

public zp_fw_items_select_post(id, itemid, ignorecost)
{
	if (itemid != g_ItemId)
		return;

	g_Has |= (1 << (id & 31));

	/* zombies are normally limited to the knife: allow the smoke grenade as well, and take it in hand */
	cs_set_player_weap_restrict(id, true, (1 << CSW_KNIFE) | (1 << CSW_SMOKEGRENADE), CSW_KNIFE);
	give_item_smoke(id);
	zpru_hud_set(ZPRU_ZONE_LOW_CENTRE, ZPRU_COLOR_ZOMBIE, 4.0);
	show_hudmessage(id, "%L", id, "ZPRU_ITEM_CONFBOMB_H_READY");
}

give_item_smoke(id)
{
	new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "weapon_smokegrenade"));
	if (!pev_valid(ent))
		return;
	new Float:origin[3];
	pev(id, pev_origin, origin);
	set_pev(ent, pev_origin, origin);
	set_pev(ent, pev_spawnflags, pev(ent, pev_spawnflags) | SF_NORESPAWN);
	dllfunc(DLLFunc_Spawn, ent);
	new save = pev(ent, pev_solid);
	dllfunc(DLLFunc_Touch, ent, id);
	if (pev(ent, pev_solid) == save)
		engfunc(EngFunc_RemoveEntity, ent);
	engclient_cmd(id, "weapon_smokegrenade");
}

/* ----------------------------------------------------------------- the bomb */

/* the smoke grenade a bomb holder throws becomes a bomb: our fuse, a glow, a trail */
public fw_SetModel(ent, const model[])
{
	if (!pev_valid(ent) || !equal(model, g_SmokeModel))
		return FMRES_IGNORED;

	/* a thrown grenade already has its fuse time; a dropped one does not */
	new Float:dmgtime;
	pev(ent, pev_dmgtime, dmgtime);
	if (dmgtime == 0.0)
		return FMRES_IGNORED;

	new owner = pev(ent, pev_owner);
	if (owner < 1 || owner > g_MaxPlayers || !(g_Has & (1 << (owner & 31))))
		return FMRES_IGNORED;

	g_Has &= ~(1 << (owner & 31));
	/* one bomb per purchase: back to the knife only */
	cs_set_player_weap_restrict(owner, true, (1 << CSW_KNIFE), CSW_KNIFE);

	set_pev(ent, pev_iuser4, BOMB_MAGIC);
	set_pev(ent, pev_dmgtime, get_gametime() + g_Fuse);

	new Float:color[3];
	color[0] = float(g_Color[0]);
	color[1] = float(g_Color[1]);
	color[2] = float(g_Color[2]);
	set_pev(ent, pev_rendermode, kRenderNormal);
	set_pev(ent, pev_renderfx, kRenderFxGlowShell);
	set_pev(ent, pev_rendercolor, color);
	set_pev(ent, pev_renderamt, float(zpru_ui_glow_max()));
	zpru_fx_trail(ent, g_Sprite, g_Color[0], g_Color[1], g_Color[2], 8, 10);
	return FMRES_IGNORED;
}

/* a bomb that hits something explodes at once (next think) */
public fw_GrenadeTouch(ent, other)
{
	if (!g_ExplodeOnTouch || !pev_valid(ent) || pev(ent, pev_iuser4) != BOMB_MAGIC)
		return HAM_IGNORED;
	set_pev(ent, pev_dmgtime, get_gametime());
	return HAM_IGNORED;
}

public fw_GrenadeThink(ent)
{
	if (!pev_valid(ent) || pev(ent, pev_iuser4) != BOMB_MAGIC)
		return HAM_IGNORED;

	new Float:dmgtime;
	pev(ent, pev_dmgtime, dmgtime);
	if (dmgtime > get_gametime())
		return HAM_IGNORED;

	explode(ent);
	engfunc(EngFunc_RemoveEntity, ent);
	return HAM_SUPERCEDE;
}

explode(ent)
{
	new Float:origin[3], iorigin[3];
	pev(ent, pev_origin, origin);
	FVecIVec(origin, iorigin);

	/* a cloud of expanding rings and a soft flash instead of an explosion sprite */
	zpru_fx_ring(iorigin, g_Sprite, g_Color[0], g_Color[1], g_Color[2], floatround(g_Radius), 8, 22, 160);
	zpru_fx_ring(iorigin, g_Sprite, g_Color[0], g_Color[1], g_Color[2], floatround(g_Radius * 0.6), 6, 14, 160);
	zpru_fx_flash(iorigin, g_Color[0], g_Color[1], g_Color[2], 50, 10, 15);
	if (g_ExplodeSound[0])
		engfunc(EngFunc_EmitAmbientSound, 0, origin, g_ExplodeSound, 1.0, ATTN_NORM, 0, PITCH_NORM);

	/* every human inside the radius (no walls in between) is confused */
	new id, Float:vorigin[3], Float:frac;
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_alive(id) || zp_core_is_zombie(id))
			continue;
		pev(id, pev_origin, vorigin);
		if (get_distance_f(origin, vorigin) > g_Radius)
			continue;
		engfunc(EngFunc_TraceLine, origin, vorigin, IGNORE_MONSTERS, ent, 0);
		get_tr2(0, TR_flFraction, frac);
		if (frac < 1.0)
			continue;
		confuse(id);
	}
}

/* ---------------------------------------------------------------- confusion */

confuse(id)
{
	g_Confused |= (1 << (id & 31));
	g_FadeUntil[id] = 0.0;

	remove_task(id + TASK_CONFUSE);
	remove_task(id + TASK_END);
	set_task(g_ShakeInterval, "task_confuse", id + TASK_CONFUSE, _, _, "b");
	set_task(g_Duration, "task_end", id + TASK_END);

	zpru_hud_set(ZPRU_ZONE_LOW_CENTRE, ZPRU_COLOR_WARNING, 3.0);
	show_hudmessage(id, "%L", id, "ZPRU_ITEM_CONFBOMB_H_CONFUSED");
	tick(id);
}

/* every tick: shake the view, refresh the mist, mark him with a ring */
public task_confuse(taskid)
{
	new id = taskid - TASK_CONFUSE;
	if (!is_user_alive(id))
	{
		unconfuse(id);
		return;
	}
	tick(id);
}

tick(id)
{
	new Float:now = get_gametime();

	if (g_ViewShake > 0.0)
	{
		new Float:punch[3];
		punch[0] = random_float(-g_ViewShake, g_ViewShake);
		punch[1] = random_float(-g_ViewShake, g_ViewShake);
		punch[2] = 0.0;
		set_pev(id, pev_punchangle, punch);
	}
	if (g_TintAlpha > 0 && now >= g_FadeUntil[id])
	{
		g_FadeUntil[id] = now + FADE_REFRESH;
		zpru_screen_flash(id, g_Color[0], g_Color[1], g_Color[2], g_TintAlpha, 0.5, FADE_REFRESH);
	}
	if (g_Markers && now >= g_MarkerAt[id])
	{
		g_MarkerAt[id] = now + MARKER_GAP;
		new origin[3];
		get_user_origin(id, origin);
		origin[2] += 30;
		zpru_fx_ring(origin, g_Sprite, g_Color[0], g_Color[1], g_Color[2], 24, 6, 6, 200);
	}
}

public task_end(taskid)
{
	unconfuse(taskid - TASK_END);
}

unconfuse(id)
{
	remove_task(id + TASK_CONFUSE);
	remove_task(id + TASK_END);
	g_Confused &= ~(1 << (id & 31));
}

/* ------------------------------------------------- what a confused human sees */

/* for a confused viewer every zombie is drawn with a human model. The very first check is a cheap global
 * one, so the hook costs nothing while nobody is confused. */
public fw_AddToFullPack_Post(es, e, ent, host, hostflags, player, pSet)
{
	if (!g_Confused || !player || !g_ZombiesAsHumans || !g_HumanModelIdx)
		return FMRES_IGNORED;
	if (host < 1 || host > g_MaxPlayers || ent == host || ent < 1 || ent > g_MaxPlayers)
		return FMRES_IGNORED;
	if (!(g_Confused & (1 << (host & 31))) || !zp_core_is_zombie(ent))
		return FMRES_IGNORED;

	set_es(es, ES_ModelIndex, g_HumanModelIdx);
	return FMRES_IGNORED;
}

/* ------------------------------------------------------------------ cleanup */

public ev_new_round()
{
	new id;
	for (id = 1; id <= g_MaxPlayers; id++)
		unconfuse(id);
	g_Has = 0;
}

public zp_fw_core_infect_post(id, attacker)
{
	unconfuse(id);
	g_Has &= ~(1 << (id & 31));
}

public zp_fw_core_cure_post(id, attacker)
{
	g_Has &= ~(1 << (id & 31));
}

public client_disconnected(id)
{
	unconfuse(id);
	g_Has &= ~(1 << (id & 31));
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_ITEM_CONFBOMB_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_ITEM_CONFBOMB_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new arg[8];
	read_argv(1, arg, charsmax(arg));

	/* confuse the admin himself for the normal time, to see the mist, the shake and the markers */
	if (equali(arg, "me") && id >= 1 && id <= g_MaxPlayers && is_user_alive(id))
	{
		confuse(id);
		return PLUGIN_HANDLED;
	}

	new yn[24], i, holders, confused;
	for (i = 1; i <= g_MaxPlayers; i++)
	{
		if (g_Has & (1 << (i & 31)))
			holders++;
		if (g_Confused & (1 << (i & 31)))
			confused++;
	}

	console_print(id, "%L", id, "ZPRU_ITEM_CONFBOMB_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_ITEM_CONFBOMB_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_ITEM_CONFBOMB_T_ITEM", g_ItemName, g_ItemId, g_Cost);
	console_print(id, "%L", id, "ZPRU_ITEM_CONFBOMB_T_BOMB", g_Radius, g_Duration, g_Fuse);
	yesno(id, bool:(g_HumanModelIdx != 0), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_ITEM_CONFBOMB_T_MODEL", g_HumanModelName, yn);
	yesno(id, bool:(g_Sprite != 0), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_ITEM_CONFBOMB_T_FX", g_SpriteName, yn);
	console_print(id, "%L", id, "ZPRU_ITEM_CONFBOMB_T_NOW", holders, confused);
	console_print(id, "%L", id, "ZPRU_ITEM_CONFBOMB_T_HELP");
	return PLUGIN_HANDLED;
}
