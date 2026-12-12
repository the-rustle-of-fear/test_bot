/*
 * ZPRU Core - foundation of the zpru_custom layer. No gameplay.
 *  - shared contract (include/zpru.inc): UI palette + HUD zones, test registry, access flags
 *  - applies configs/zpru_custom/zpru_overrides.cfg (standard ZP cvars) without touching ZP files
 *  - command: zpru_test_core
 * Config : configs/zpru_custom/core.json , configs/zpru_custom/zpru_ui.json
 * Lang   : data/lang/zpru_custom/zpru_core.txt
 */
#include <amxmodx>
#include <amxmisc>
#include <zpru>

#define PLUGIN_ID	"core"
#define TASK_OVR	7301

/* Built-in fallbacks: used only if a JSON file or key is missing. */
new const g_ColorKeys[][] = { "human", "zombie", "reward", "warning", "neutral" };
new const g_ZoneKeys[][]  = { "top_left", "top_centre", "low_centre", "right_middle", "left_middle", "crosshair", "summary" };

new g_Palette[_:ZPRU_COLOR_COUNT][3] =
{
	{ 150, 210, 230 }, { 230, 160, 100 }, { 230, 190, 70 }, { 220, 80, 70 }, { 235, 235, 235 }
};
new Float:g_Zones[_:ZPRU_ZONE_COUNT][2] =
{
	{ 0.01, 0.30 }, { -1.0, 0.22 }, { -1.0, 0.78 }, { 0.82, 0.55 }, { 0.01, 0.45 }, { -1.0, 0.56 }, { -1.0, 0.34 }
};
new g_GlowMax = 15;

new bool:g_ApplyOverrides = true;
new Float:g_OverridesDelay = 3.0;
new g_OverridesFile[64] = "zpru_overrides.cfg";
new g_TestAccessStr[24] = "l";
new g_TestAccess = ADMIN_RCON;

new bool:g_CoreJsonOk, bool:g_UiJsonOk;

/* overrides report */
new bool:g_OvrDone, bool:g_OvrFileFound;
new g_OvrApplied, g_OvrBad;
new Array:g_OvrMissing;

/* test registry */
new Array:g_TestId, Array:g_TestKey, Array:g_TestCmd;

public plugin_natives()
{
	register_library("zpru_core");

	register_native("zpru_core_version", "native_version");
	register_native("zpru_test_access", "native_test_access");
	register_native("zpru_ui_color", "native_ui_color");
	register_native("zpru_ui_zone", "native_ui_zone");
	register_native("zpru_ui_glow_max", "native_ui_glow_max");
	register_native("zpru_testmenu_add", "native_testmenu_add");
	register_native("zpru_testmenu_count", "native_testmenu_count");
	register_native("zpru_testmenu_get", "native_testmenu_get");

	g_TestId = ArrayCreate(32);
	g_TestKey = ArrayCreate(64);
	g_TestCmd = ArrayCreate(64);
	g_OvrMissing = ArrayCreate(64);
}

public plugin_precache()
{
	/* precache runs for every plugin before any plugin_init, so the data is ready for all.
	 * The dictionary must be registered first: the loaders below log with %L. */
	zpru_register_lang(PLUGIN_ID);
	load_core_json();
	load_ui_json();
}

public plugin_init()
{
	register_plugin("ZPRU Core", ZPRU_VERSION_STR, "ZPRU");

	register_concmd("zpru_test_core", "cmd_test", g_TestAccess, "ZPRU_CORE_CMD_TEST", -1, true);
	registry_add(PLUGIN_ID, "ZPRU_CORE_TESTNAME", "zpru_test_core");
}

public plugin_cfg()
{
	if (!g_ApplyOverrides)
		return;

	if (g_OverridesDelay > 0.0)
		set_task(g_OverridesDelay, "task_overrides", TASK_OVR);
	else
		task_overrides();
}

/* ------------------------------------------------------------------ config */

load_core_json()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_CORE_LOG_NOCONF", "core.json");
		return;
	}
	g_CoreJsonOk = true;

	if (json_object_has_value(j, "apply_overrides"))
		g_ApplyOverrides = json_object_get_bool(j, "apply_overrides");
	if (json_object_has_value(j, "overrides_delay"))
		g_OverridesDelay = json_object_get_real(j, "overrides_delay");
	if (json_object_has_value(j, "overrides_file"))
		json_object_get_string(j, "overrides_file", g_OverridesFile, charsmax(g_OverridesFile));
	if (json_object_has_value(j, "test_access"))
		json_object_get_string(j, "test_access", g_TestAccessStr, charsmax(g_TestAccessStr));
	json_free(j);

	/* an empty/invalid flag string must never open the test commands to everyone */
	g_TestAccess = read_flags(g_TestAccessStr);
	if (!g_TestAccess)
	{
		g_TestAccess = ADMIN_RCON;
		copy(g_TestAccessStr, charsmax(g_TestAccessStr), "l");
	}
}

load_ui_json()
{
	new JSON:j = zpru_cfg_load("zpru_ui");
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_CORE_LOG_NOCONF", "zpru_ui.json");
		return;
	}
	g_UiJsonOk = true;

	new key[48], i, c;
	for (i = 0; i < _:ZPRU_COLOR_COUNT; i++)
	{
		formatex(key, charsmax(key), "palette.%s", g_ColorKeys[i]);
		if (!json_object_has_value(j, key, JSONArray, true))
			continue;
		new JSON:arr = json_object_get_value(j, key, true);
		if (arr == Invalid_JSON)
			continue;
		if (json_array_get_count(arr) >= 3)
		{
			for (c = 0; c < 3; c++)
				g_Palette[i][c] = clamp(json_array_get_number(arr, c), 0, 255);
		}
		json_free(arr);
	}

	for (i = 0; i < _:ZPRU_ZONE_COUNT; i++)
	{
		formatex(key, charsmax(key), "zones.%s.x", g_ZoneKeys[i]);
		if (json_object_has_value(j, key, JSONNumber, true))
			g_Zones[i][0] = floatclamp(json_object_get_real(j, key, true), -1.0, 1.0);
		formatex(key, charsmax(key), "zones.%s.y", g_ZoneKeys[i]);
		if (json_object_has_value(j, key, JSONNumber, true))
			g_Zones[i][1] = floatclamp(json_object_get_real(j, key, true), -1.0, 1.0);
	}

	if (json_object_has_value(j, "glow_max", JSONNumber))
		g_GlowMax = clamp(json_object_get_number(j, "glow_max"), 0, 255);

	json_free(j);
}

/* --------------------------------------------------------------- overrides */

public task_overrides()
{
	new dir[96], path[192], line[192], name[64], value[128];
	get_configsdir(dir, charsmax(dir));
	formatex(path, charsmax(path), "%s/zpru_custom/%s", dir, g_OverridesFile);

	g_OvrDone = true;
	g_OvrApplied = 0;
	g_OvrBad = 0;
	ArrayClear(g_OvrMissing);

	new fp = fopen(path, "rt");
	if (!fp)
	{
		g_OvrFileFound = false;
		log_amx("%L", LANG_SERVER, "ZPRU_CORE_LOG_NOFILE", path);
		return;
	}
	g_OvrFileFound = true;

	while (!feof(fp))
	{
		fgets(fp, line, charsmax(line));
		trim(line);
		if (!line[0] || line[0] == '/' || line[0] == ';' || line[0] == '#')
			continue;

		name[0] = 0;
		value[0] = 0;
		if (parse(line, name, charsmax(name), value, charsmax(value)) < 2)
		{
			g_OvrBad++;
			continue;
		}
		if (!cvar_exists(name))
		{
			ArrayPushString(g_OvrMissing, name);
			continue;
		}
		set_cvar_string(name, value);
		g_OvrApplied++;
	}
	fclose(fp);

	log_amx("%L", LANG_SERVER, "ZPRU_CORE_LOG_APPLIED", g_OverridesFile, g_OvrApplied, ArraySize(g_OvrMissing), g_OvrBad);
}

/* ---------------------------------------------------------------- registry */

registry_add(const plugin_id[], const lang_key[], const command[])
{
	if (!plugin_id[0] || !lang_key[0] || !command[0])
		return -1;

	new i, count = ArraySize(g_TestId), cur[32];
	for (i = 0; i < count; i++)
	{
		ArrayGetString(g_TestId, i, cur, charsmax(cur));
		if (equal(cur, plugin_id))
		{
			ArraySetString(g_TestKey, i, lang_key);
			ArraySetString(g_TestCmd, i, command);
			return i;
		}
	}
	ArrayPushString(g_TestId, plugin_id);
	ArrayPushString(g_TestKey, lang_key);
	ArrayPushString(g_TestCmd, command);
	return count;
}

/* ----------------------------------------------------------------- natives */

public native_version(plugin, params)
{
	return ZPRU_VERSION_NUM;
}

public native_test_access(plugin, params)
{
	return g_TestAccess;
}

public native_ui_glow_max(plugin, params)
{
	return g_GlowMax;
}

public native_ui_color(plugin, params)
{
	new c = get_param(1);
	if (c < 0 || c >= _:ZPRU_COLOR_COUNT)
	{
		log_error(AMX_ERR_NATIVE, "%L", LANG_SERVER, "ZPRU_CORE_ERR_RANGE", c);
		return 0;
	}
	set_param_byref(2, g_Palette[c][0]);
	set_param_byref(3, g_Palette[c][1]);
	set_param_byref(4, g_Palette[c][2]);
	return 1;
}

public native_ui_zone(plugin, params)
{
	new z = get_param(1);
	if (z < 0 || z >= _:ZPRU_ZONE_COUNT)
	{
		log_error(AMX_ERR_NATIVE, "%L", LANG_SERVER, "ZPRU_CORE_ERR_RANGE", z);
		return 0;
	}
	set_float_byref(2, g_Zones[z][0]);
	set_float_byref(3, g_Zones[z][1]);
	return 1;
}

public native_testmenu_add(plugin, params)
{
	if (params != 3)
	{
		log_error(AMX_ERR_NATIVE, "%L", LANG_SERVER, "ZPRU_CORE_ERR_PARAMS", params);
		return -1;
	}
	new pid[32], key[64], cmd[64];
	get_string(1, pid, charsmax(pid));
	get_string(2, key, charsmax(key));
	get_string(3, cmd, charsmax(cmd));
	return registry_add(pid, key, cmd);
}

public native_testmenu_count(plugin, params)
{
	return ArraySize(g_TestId);
}

public native_testmenu_get(plugin, params)
{
	if (params != 7)
	{
		log_error(AMX_ERR_NATIVE, "%L", LANG_SERVER, "ZPRU_CORE_ERR_PARAMS", params);
		return 0;
	}
	new idx = get_param(1);
	if (idx < 0 || idx >= ArraySize(g_TestId))
		return 0;

	new buf[64];
	ArrayGetString(g_TestId, idx, buf, charsmax(buf));
	set_string(2, buf, get_param(3));
	ArrayGetString(g_TestKey, idx, buf, charsmax(buf));
	set_string(4, buf, get_param(5));
	ArrayGetString(g_TestCmd, idx, buf, charsmax(buf));
	set_string(6, buf, get_param(7));
	return 1;
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_CORE_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_CORE_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new yn[24], dir[96], i, n;
	get_configsdir(dir, charsmax(dir));

	console_print(id, "%L", id, "ZPRU_CORE_T_HEADER", ZPRU_VERSION_STR);
	console_print(id, "%L", id, "ZPRU_CORE_T_CFGDIR", dir);

	yesno(id, g_CoreJsonOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_CORE_T_JSON", "core.json", yn);
	yesno(id, g_UiJsonOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_CORE_T_JSON", "zpru_ui.json", yn);
	console_print(id, "%L", id, "ZPRU_CORE_T_ACCESS", g_TestAccessStr);

	if (!g_ApplyOverrides)
		console_print(id, "%L", id, "ZPRU_CORE_T_OVR_OFF");
	else if (!g_OvrDone)
		console_print(id, "%L", id, "ZPRU_CORE_T_OVR_WAIT", g_OverridesFile, g_OverridesDelay);
	else
	{
		yesno(id, g_OvrFileFound, yn, charsmax(yn));
		console_print(id, "%L", id, "ZPRU_CORE_T_OVR", g_OverridesFile, yn, g_OvrApplied, ArraySize(g_OvrMissing), g_OvrBad);
		new nm[64];
		n = ArraySize(g_OvrMissing);
		for (i = 0; i < n; i++)
		{
			ArrayGetString(g_OvrMissing, i, nm, charsmax(nm));
			console_print(id, "%L", id, "ZPRU_CORE_T_OVR_MISSING", nm);
		}
	}

	n = ArraySize(g_TestId);
	console_print(id, "%L", id, "ZPRU_CORE_T_REG", n);
	new pid[32], cmd[64];
	for (i = 0; i < n; i++)
	{
		ArrayGetString(g_TestId, i, pid, charsmax(pid));
		ArrayGetString(g_TestCmd, i, cmd, charsmax(cmd));
		console_print(id, "%L", id, "ZPRU_CORE_T_REG_ITEM", pid, cmd);
	}

	yesno(id, bool:LibraryExists("zp50_core", LibType_Library), yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_CORE_T_ZP", yn);

	for (i = 0; i < _:ZPRU_COLOR_COUNT; i++)
		console_print(id, "%L", id, "ZPRU_CORE_T_COLOR", g_ColorKeys[i], g_Palette[i][0], g_Palette[i][1], g_Palette[i][2]);
	for (i = 0; i < _:ZPRU_ZONE_COUNT; i++)
		console_print(id, "%L", id, "ZPRU_CORE_T_ZONE", g_ZoneKeys[i], g_Zones[i][0], g_Zones[i][1]);
	console_print(id, "%L", id, "ZPRU_CORE_T_GLOW", g_GlowMax);

	return PLUGIN_HANDLED;
}
