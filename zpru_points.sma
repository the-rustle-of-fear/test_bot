/*
 * ZPRU Points
 * Shared per-map point registry. Other plugins (altars, gift boxes, ...) ask for points by kind through
 * zpru_points.inc; admins place and delete them in game. Storage: configs/zpru_custom/points/<map>.json.
 * Admin commands: zpru_point_add <kind>, zpru_point_del [kind], zpru_point_list [kind], zpru_point_show
 * Config : configs/zpru_custom/points.json
 * Lang   : data/lang/zpru_custom/zpru_points.txt
 * Test   : zpru_test_points
 * Load order: after zpru_core, BEFORE any plugin that includes zpru_points.inc.
 */
#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <zpru>
#include <zpru_fx>
#include <zpru_points>

#define PLUGIN_ID	"points"
#define TASK_SHOW	100

/* cosmetic timing only: how often the editor markers are redrawn */
const Float:SHOW_INTERVAL = 1.0;
/* markers drawn per player and per second at most (message budget) */
const MAX_MARKERS = 48;

/* ---- config (defaults are used when points.json or a key is missing) ---- */
new g_AdminFlag[16] = "l";
new Float:g_DeleteRadius = 128.0;
new Float:g_MarkerRadius = 1500.0;
new g_MaxPerKind = 64;
new g_SpriteName[64] = "sprites/ledglow.spr";
new g_MarkerColor[3];
new bool:g_CfgOk;

new g_Access = ADMIN_RCON;
new g_Sprite;
new g_Show;
new g_Fwd;
new g_FileOk;
new g_MapFile[160];

/* parallel arrays: kind name and ground position of every saved point */
new Array:g_Kinds, Array:g_Origins;
/* map spawn positions (ground), read-only fallback */
new Array:g_Spawns;

public plugin_natives()
{
	register_library("zpru_points");
	register_native("zpru_points_count", "native_count");
	register_native("zpru_points_get", "native_get");
	register_native("zpru_points_random", "native_random");
	register_native("zpru_points_add", "native_add");
	register_native("zpru_points_remove", "native_remove");

	g_Kinds = ArrayCreate(32);
	g_Origins = ArrayCreate(3);
	g_Spawns = ArrayCreate(3);
}

public plugin_precache()
{
	register_plugin("ZPRU Points", "1.0.0", "ZPRU");
	zpru_register_lang(PLUGIN_ID);
	zpru_ui_color(ZPRU_COLOR_REWARD, g_MarkerColor[0], g_MarkerColor[1], g_MarkerColor[2]);

	load_config();
	if (g_SpriteName[0] && file_exists(g_SpriteName))
		g_Sprite = precache_model(g_SpriteName);

	prepare_folder();
	load_points();
}

public plugin_init()
{
	g_Fwd = CreateMultiForward("zpru_fw_points_changed", ET_IGNORE, FP_STRING);

	register_concmd("zpru_point_add", "cmd_add", g_Access, "ZPRU_POINTS_CMD_ADD", -1, true);
	register_concmd("zpru_point_del", "cmd_del", g_Access, "ZPRU_POINTS_CMD_DEL", -1, true);
	register_concmd("zpru_point_list", "cmd_list", g_Access, "ZPRU_POINTS_CMD_LIST", -1, true);
	register_concmd("zpru_point_show", "cmd_show", g_Access, "ZPRU_POINTS_CMD_SHOW", -1, true);

	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

public plugin_cfg()
{
	collect_spawns();
}

public client_disconnected(id)
{
	remove_task(id + TASK_SHOW);
	g_Show &= ~(1 << (id & 31));
}

/* ------------------------------------------------------------------ config */

load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j != Invalid_JSON && json_is_object(j))
	{
		g_CfgOk = true;
		zpru_cfg_str(j, "admin_flag", g_AdminFlag, charsmax(g_AdminFlag));
		zpru_cfg_float(j, "delete_radius", g_DeleteRadius);
		zpru_cfg_float(j, "marker_radius", g_MarkerRadius);
		zpru_cfg_int(j, "max_per_kind", g_MaxPerKind);
		zpru_cfg_str(j, "sprite", g_SpriteName, charsmax(g_SpriteName));
		new cname[16];
		zpru_cfg_str(j, "marker_color", cname, charsmax(cname));
		zpru_color_by_name(cname, g_MarkerColor[0], g_MarkerColor[1], g_MarkerColor[2]);
	}
	else
		log_amx("%L", LANG_SERVER, "ZPRU_POINTS_LOG_NOCONF", "points.json");
	if (j != Invalid_JSON)
		json_free(j);

	/* an empty/invalid flag string must never let everybody edit points */
	g_Access = read_flags(g_AdminFlag);
	if (!g_Access)
		g_Access = ADMIN_RCON;
	g_MaxPerKind = clamp(g_MaxPerKind, 1, 512);
	if (g_DeleteRadius < 16.0)
		g_DeleteRadius = 16.0;
}

/* ----------------------------------------------------------------- storage */

prepare_folder()
{
	new dir[96], folder[128], map[64], i;
	get_configsdir(dir, charsmax(dir));
	formatex(folder, charsmax(folder), "%s/zpru_custom/points", dir);
	if (!dir_exists(folder))
		mkdir(folder);

	/* map names can contain a folder part: keep the file name safe */
	get_mapname(map, charsmax(map));
	for (i = 0; map[i]; i++)
	{
		if (map[i] == '/' || map[i] == 92 || map[i] == ':')   /* 92 = backslash */
			map[i] = '_';
	}
	formatex(g_MapFile, charsmax(g_MapFile), "%s/%s.json", folder, map);
}

load_points()
{
	g_FileOk = false;
	if (!file_exists(g_MapFile))
		return;
	new JSON:root = json_parse(g_MapFile, true, true);
	if (root == Invalid_JSON)
		return;
	if (!json_is_object(root) || !json_object_has_value(root, "points", JSONArray))
	{
		json_free(root);
		return;
	}
	g_FileOk = true;

	new JSON:arr = json_object_get_value(root, "points");
	new i, n = json_array_get_count(arr), kind[32], Float:origin[3];
	for (i = 0; i < n; i++)
	{
		new JSON:obj = json_array_get_value(arr, i);
		if (obj == Invalid_JSON)
			continue;
		kind[0] = 0;
		zpru_cfg_str(obj, "kind", kind, charsmax(kind));
		if (valid_kind(kind) && json_object_has_value(obj, "origin", JSONArray))
		{
			new JSON:o = json_object_get_value(obj, "origin");
			if (json_array_get_count(o) >= 3)
			{
				origin[0] = json_array_get_real(o, 0);
				origin[1] = json_array_get_real(o, 1);
				origin[2] = json_array_get_real(o, 2);
				if (count_kind(kind) < g_MaxPerKind)
				{
					ArrayPushString(g_Kinds, kind);
					ArrayPushArray(g_Origins, origin);
				}
			}
			json_free(o);
		}
		json_free(obj);
	}
	json_free(arr);
	json_free(root);
}

bool:save_points()
{
	new JSON:root = json_init_object();
	new JSON:arr = json_init_array();
	new i, n = ArraySize(g_Kinds), kind[32], Float:origin[3];
	for (i = 0; i < n; i++)
	{
		ArrayGetString(g_Kinds, i, kind, charsmax(kind));
		ArrayGetArray(g_Origins, i, origin);

		new JSON:obj = json_init_object();
		new JSON:pos = json_init_array();
		json_object_set_string(obj, "kind", kind);
		json_array_append_real(pos, origin[0]);
		json_array_append_real(pos, origin[1]);
		json_array_append_real(pos, origin[2]);
		json_object_set_value(obj, "origin", pos);
		json_array_append_value(arr, obj);
		json_free(pos);
		json_free(obj);
	}
	json_object_set_value(root, "points", arr);
	new bool:ok = json_serial_to_file(root, g_MapFile, true);
	json_free(arr);
	json_free(root);
	if (ok)
		g_FileOk = true;
	return ok;
}

/* map spawn points, converted to ground position (spawn entities sit at player-origin height) */
collect_spawns()
{
	new ent, Float:origin[3];
	ArrayClear(g_Spawns);
	ent = 0;
	while ((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", "info_player_deathmatch")))
	{
		pev(ent, pev_origin, origin);
		origin[2] -= 36.0;
		ArrayPushArray(g_Spawns, origin);
	}
	ent = 0;
	while ((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", "info_player_start")))
	{
		pev(ent, pev_origin, origin);
		origin[2] -= 36.0;
		ArrayPushArray(g_Spawns, origin);
	}
}

/* ----------------------------------------------------------------- registry */

/* a kind is 1-31 characters: letters, digits and underscore */
bool:valid_kind(const kind[])
{
	new i, len = strlen(kind);
	if (len < 1 || len > 31)
		return false;
	for (i = 0; i < len; i++)
	{
		new c = kind[i];
		if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_'))
			return false;
	}
	return true;
}

count_kind(const kind[])
{
	new i, n = ArraySize(g_Kinds), count, cur[32];
	for (i = 0; i < n; i++)
	{
		ArrayGetString(g_Kinds, i, cur, charsmax(cur));
		if (equali(cur, kind))
			count++;
	}
	return count;
}

/* global index of the nth point of a kind, or -1 */
find_nth(const kind[], nth)
{
	new i, n = ArraySize(g_Kinds), seen, cur[32];
	for (i = 0; i < n; i++)
	{
		ArrayGetString(g_Kinds, i, cur, charsmax(cur));
		if (equali(cur, kind) && seen++ == nth)
			return i;
	}
	return -1;
}

changed(const kind[])
{
	new ret;
	ExecuteForward(g_Fwd, ret, kind);
}

/* adds a point and saves; returns the new count of the kind or -1 */
add_point(const kind[], const Float:origin[3])
{
	if (!valid_kind(kind) || count_kind(kind) >= g_MaxPerKind)
		return -1;
	ArrayPushString(g_Kinds, kind);
	ArrayPushArray(g_Origins, origin);
	save_points();
	changed(kind);
	return count_kind(kind);
}

bool:remove_index(gi)
{
	if (gi < 0 || gi >= ArraySize(g_Kinds))
		return false;
	new kind[32];
	ArrayGetString(g_Kinds, gi, kind, charsmax(kind));
	ArrayDeleteItem(g_Kinds, gi);
	ArrayDeleteItem(g_Origins, gi);
	save_points();
	changed(kind);
	return true;
}

/* ----------------------------------------------------------------- natives */

public native_count(plugin, params)
{
	new kind[32];
	get_string(1, kind, charsmax(kind));
	return count_kind(kind);
}

public native_get(plugin, params)
{
	new kind[32], Float:origin[3];
	get_string(1, kind, charsmax(kind));
	new gi = find_nth(kind, get_param(2));
	if (gi < 0)
		return 0;
	ArrayGetArray(g_Origins, gi, origin);
	set_array_f(3, origin, 3);
	return 1;
}

public native_random(plugin, params)
{
	new kind[32], Float:origin[3];
	get_string(1, kind, charsmax(kind));

	new n = count_kind(kind);
	if (n > 0)
	{
		ArrayGetArray(g_Origins, find_nth(kind, random_num(0, n - 1)), origin);
		set_array_f(2, origin, 3);
		return 1;
	}
	if (get_param(3) && ArraySize(g_Spawns) > 0)
	{
		ArrayGetArray(g_Spawns, random_num(0, ArraySize(g_Spawns) - 1), origin);
		set_array_f(2, origin, 3);
		return 1;
	}
	return 0;
}

public native_add(plugin, params)
{
	new kind[32], Float:origin[3];
	get_string(1, kind, charsmax(kind));
	get_array_f(2, origin, 3);
	return add_point(kind, origin);
}

public native_remove(plugin, params)
{
	new kind[32];
	get_string(1, kind, charsmax(kind));
	return remove_index(find_nth(kind, get_param(2))) ? 1 : 0;
}

/* ---------------------------------------------------------------- commands */

/* the player's feet position */
get_ground(id, Float:origin[3])
{
	pev(id, pev_origin, origin);
	origin[2] -= (pev(id, pev_flags) & FL_DUCKING) ? 18.0 : 36.0;
}

public cmd_add(id, level, cid)
{
	if (!cmd_access(id, level, cid, 2))
		return PLUGIN_HANDLED;
	if (!id)
	{
		console_print(id, "%L", id, "ZPRU_POINTS_NEED_PLAYER");
		return PLUGIN_HANDLED;
	}

	new kind[32], Float:origin[3];
	read_argv(1, kind, charsmax(kind));
	if (!valid_kind(kind))
	{
		console_print(id, "%L", id, "ZPRU_POINTS_BAD_KIND");
		return PLUGIN_HANDLED;
	}
	get_ground(id, origin);
	new count = add_point(kind, origin);
	if (count < 0)
	{
		console_print(id, "%L", id, "ZPRU_POINTS_FULL", g_MaxPerKind);
		return PLUGIN_HANDLED;
	}
	console_print(id, "%L", id, "ZPRU_POINTS_ADDED", kind, count - 1, origin[0], origin[1], origin[2], count);
	draw_markers(id);
	return PLUGIN_HANDLED;
}

public cmd_del(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;
	if (!id)
	{
		console_print(id, "%L", id, "ZPRU_POINTS_NEED_PLAYER");
		return PLUGIN_HANDLED;
	}

	new kind[32], cur[32], Float:me[3], Float:origin[3], Float:best = g_DeleteRadius, Float:d, bestgi = -1, i;
	read_argv(1, kind, charsmax(kind));
	get_ground(id, me);

	for (i = 0; i < ArraySize(g_Kinds); i++)
	{
		ArrayGetString(g_Kinds, i, cur, charsmax(cur));
		if (kind[0] && !equali(cur, kind))
			continue;
		ArrayGetArray(g_Origins, i, origin);
		d = get_distance_f(me, origin);
		if (d <= best)
		{
			best = d;
			bestgi = i;
		}
	}
	if (bestgi < 0)
	{
		console_print(id, "%L", id, "ZPRU_POINTS_NONE_NEAR", g_DeleteRadius);
		return PLUGIN_HANDLED;
	}
	ArrayGetString(g_Kinds, bestgi, cur, charsmax(cur));
	remove_index(bestgi);
	console_print(id, "%L", id, "ZPRU_POINTS_DELETED", cur, count_kind(cur));
	return PLUGIN_HANDLED;
}

public cmd_list(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new kind[32], cur[32], Float:origin[3], i, n = ArraySize(g_Kinds);
	read_argv(1, kind, charsmax(kind));

	if (kind[0])
	{
		/* all points of one kind, numbered */
		new nth;
		console_print(id, "%L", id, "ZPRU_POINTS_L_KIND", kind, count_kind(kind));
		for (i = 0; i < n; i++)
		{
			ArrayGetString(g_Kinds, i, cur, charsmax(cur));
			if (!equali(cur, kind))
				continue;
			ArrayGetArray(g_Origins, i, origin);
			console_print(id, "%L", id, "ZPRU_POINTS_L_ITEM", nth++, origin[0], origin[1], origin[2]);
		}
		return PLUGIN_HANDLED;
	}

	/* every kind once, with its count */
	console_print(id, "%L", id, "ZPRU_POINTS_L_ALL", n);
	for (i = 0; i < n; i++)
	{
		if (!first_of_kind(i))
			continue;
		ArrayGetString(g_Kinds, i, cur, charsmax(cur));
		console_print(id, "%L", id, "ZPRU_POINTS_L_KIND", cur, count_kind(cur));
	}
	return PLUGIN_HANDLED;
}

/* true when no earlier point has the same kind (used to print each kind once) */
first_of_kind(gi)
{
	new i, kind[32], cur[32];
	ArrayGetString(g_Kinds, gi, kind, charsmax(kind));
	for (i = 0; i < gi; i++)
	{
		ArrayGetString(g_Kinds, i, cur, charsmax(cur));
		if (equali(cur, kind))
			return 0;
	}
	return 1;
}

public cmd_show(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;
	if (!id)
	{
		console_print(id, "%L", id, "ZPRU_POINTS_NEED_PLAYER");
		return PLUGIN_HANDLED;
	}

	if (g_Show & (1 << (id & 31)))
	{
		g_Show &= ~(1 << (id & 31));
		remove_task(id + TASK_SHOW);
		console_print(id, "%L", id, "ZPRU_POINTS_SHOW_OFF");
	}
	else
	{
		g_Show |= (1 << (id & 31));
		set_task(SHOW_INTERVAL, "task_show", id + TASK_SHOW, _, _, "b");
		console_print(id, "%L", id, "ZPRU_POINTS_SHOW_ON", g_MarkerRadius);
		draw_markers(id);
	}
	return PLUGIN_HANDLED;
}

public task_show(taskid)
{
	new id = taskid - TASK_SHOW;
	if (!is_user_connected(id))
	{
		remove_task(taskid);
		return;
	}
	draw_markers(id);
}

/* a beam column on every saved point near the admin (only this admin sees them) */
draw_markers(id)
{
	if (!g_Sprite || !is_user_alive(id))
		return;
	new Float:me[3], Float:origin[3], iorigin[3], i, drawn, n = ArraySize(g_Origins);
	pev(id, pev_origin, me);
	for (i = 0; i < n && drawn < MAX_MARKERS; i++)
	{
		ArrayGetArray(g_Origins, i, origin);
		if (get_distance_f(me, origin) > g_MarkerRadius)
			continue;
		FVecIVec(origin, iorigin);
		zpru_fx_marker(id, iorigin, g_Sprite, g_MarkerColor[0], g_MarkerColor[1], g_MarkerColor[2]);
		drawn++;
	}
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_POINTS_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_POINTS_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new yn[24], cur[32], i, n = ArraySize(g_Kinds);
	console_print(id, "%L", id, "ZPRU_POINTS_T_HEADER");
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_POINTS_T_JSON", yn);
	yesno(id, bool:g_FileOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_POINTS_T_FILE", g_MapFile, yn);
	console_print(id, "%L", id, "ZPRU_POINTS_T_TOTAL", n, ArraySize(g_Spawns), g_MaxPerKind);
	for (i = 0; i < n; i++)
	{
		if (!first_of_kind(i))
			continue;
		ArrayGetString(g_Kinds, i, cur, charsmax(cur));
		console_print(id, "%L", id, "ZPRU_POINTS_L_KIND", cur, count_kind(cur));
	}
	return PLUGIN_HANDLED;
}
