/*
 * ZPRU shared contract (zpru.inc) - v1.3.0
 * Provided by: zpru_core.amxx  (must be listed BEFORE every plugin that includes this file)
 * Rule: this file stays backwards-compatible. New natives may be added, old ones never change.
 */
#if defined _zpru_included
	#endinput
#endif
#define _zpru_included

#include <amxmodx>
#include <amxmisc>
#include <json>

#pragma reqlib zpru_core
#if !defined AMXMODX_NOAUTOLOAD
	#pragma loadlib zpru_core
#endif

#define ZPRU_VERSION_NUM	130
#define ZPRU_VERSION_STR	"1.3.0"

/* ---- UI palette (values come from configs/zpru_custom/zpru_ui.json) ---- */
enum ZpruColor
{
	ZPRU_COLOR_HUMAN = 0,
	ZPRU_COLOR_ZOMBIE,
	ZPRU_COLOR_REWARD,
	ZPRU_COLOR_WARNING,
	ZPRU_COLOR_NEUTRAL,
	ZPRU_COLOR_COUNT
}

/* ---- HUD zones (values come from zpru_ui.json) ---- */
enum ZpruZone
{
	ZPRU_ZONE_TOP_LEFT = 0,		// level / rank
	ZPRU_ZONE_TOP_CENTRE,		// announcements
	ZPRU_ZONE_LOW_CENTRE,		// hints
	ZPRU_ZONE_RIGHT_MIDDLE,		// cooldowns
	ZPRU_ZONE_LEFT_MIDDLE,		// event currency
	ZPRU_ZONE_CROSSHAIR,		// damage numbers, just below the crosshair (added in 1.2.0)
	ZPRU_ZONE_SUMMARY,		// round summaries and result tables, above the centre (added in 1.3.0)
	ZPRU_ZONE_COUNT
}

/* ---- Natives ---- */

/* Returns ZPRU_VERSION_NUM of the running core. */
native zpru_core_version();

/* Admin flag bits that may run zpru_test_* commands (from core.json "test_access"). Never 0. */
native zpru_test_access();

/* Palette colour. Returns 1, or 0 if the colour index is invalid. */
native zpru_ui_color(ZpruColor:color, &red, &green, &blue);

/* HUD zone position for set_hudmessage. Returns 1, or 0 if the zone index is invalid. */
native zpru_ui_zone(ZpruZone:zone, &Float:x, &Float:y);

/* Maximum glow amount allowed by the UI rules. */
native zpru_ui_glow_max();

/*
 * Test registry (read by zpru_testmenu).
 * plugin_id : short id, e.g. "nocrosshair"
 * lang_key  : dictionary key for the menu label, convention ZPRU_<ID>_TESTNAME
 * command   : console command the menu runs, convention zpru_test_<id>
 * Returns the entry index, or -1 on error. Adding the same plugin_id twice updates the entry.
 */
native zpru_testmenu_add(const plugin_id[], const lang_key[], const command[]);
native zpru_testmenu_count();
/* Returns 1 on success, 0 if index is out of range. */
native zpru_testmenu_get(index, plugin_id[], id_len, lang_key[], key_len, command[], cmd_len);

/* ---- Stocks (compiled into the calling plugin; no native needed) ---- */

/* Full path of configs/zpru_custom/<plugin_id>.json */
stock zpru_cfg_path(const plugin_id[], path[], len)
{
	new dir[96];
	get_configsdir(dir, charsmax(dir));
	return formatex(path, len, "%s/zpru_custom/%s.json", dir, plugin_id);
}

/* Parses the plugin's JSON config (comments allowed). Returns Invalid_JSON if missing/broken.
 * The caller must json_free() a valid handle. */
stock JSON:zpru_cfg_load(const plugin_id[])
{
	new path[160];
	zpru_cfg_path(plugin_id, path, charsmax(path));
	if (!file_exists(path))
		return Invalid_JSON;
	return json_parse(path, true, true);
}

/* Registers data/lang/zpru_custom/zpru_<plugin_id>.txt */
stock zpru_register_lang(const plugin_id[])
{
	new file[64];
	formatex(file, charsmax(file), "zpru_custom/zpru_%s.txt", plugin_id);
	return register_dictionary(file);
}

/*
 * One call for the standard test command:
 *  - registers console command  zpru_test_<plugin_id>  (access = zpru_test_access())
 *  - help text key              ZPRU_<ID>_CMD_TEST
 *  - menu label key             ZPRU_<ID>_TESTNAME   (added to the test registry)
 * handler signature: public handler(id, level, cid)
 */
stock zpru_register_test_cmd(const plugin_id[], const handler[])
{
	new up[32], cmd[48], helpkey[48], namekey[48];
	copy(up, charsmax(up), plugin_id);
	strtoupper(up);
	formatex(cmd, charsmax(cmd), "zpru_test_%s", plugin_id);
	formatex(helpkey, charsmax(helpkey), "ZPRU_%s_CMD_TEST", up);
	formatex(namekey, charsmax(namekey), "ZPRU_%s_TESTNAME", up);
	register_concmd(cmd, handler, zpru_test_access(), helpkey, -1, true);
	return zpru_testmenu_add(plugin_id, namekey, cmd);
}

/* Prepares set_hudmessage with a UI zone and palette colour; then call show_hudmessage(). */
stock zpru_hud_set(ZpruZone:zone, ZpruColor:color, Float:hold = 3.0, effects = 0)
{
	new r, g, b, Float:x, Float:y;
	zpru_ui_color(color, r, g, b);
	zpru_ui_zone(zone, x, y);
	set_hudmessage(r, g, b, x, y, effects, 0.0, hold, 0.1, 0.3, -1);
}

/* ---- v1.1.0: shared helpers for every plugin (JSON keys accept dot notation: "sniper.speed") ---- */

/* Each loader changes the variable ONLY when the key exists with the right type, so defaults stay. */
stock zpru_cfg_int(JSON:j, const key[], &value)
{
	if (json_object_has_value(j, key, JSONNumber, true))
		value = json_object_get_number(j, key, true);
}

stock zpru_cfg_float(JSON:j, const key[], &Float:value)
{
	if (json_object_has_value(j, key, JSONNumber, true))
		value = json_object_get_real(j, key, true);
}

stock zpru_cfg_bool(JSON:j, const key[], &bool:value)
{
	if (json_object_has_value(j, key, JSONBoolean, true))
		value = json_object_get_bool(j, key, true);
}

stock zpru_cfg_str(JSON:j, const key[], value[], len)
{
	if (json_object_has_value(j, key, JSONString, true))
		json_object_get_string(j, key, value, len, true);
}

/* Appends every string of a JSON array to a string Array (item buffer: 96 chars). */
stock zpru_cfg_list(JSON:j, const key[], Array:out)
{
	if (!json_object_has_value(j, key, JSONArray, true))
		return;
	new JSON:arr = json_object_get_value(j, key, true);
	if (arr == Invalid_JSON)
		return;
	new i, n = json_array_get_count(arr), item[96];
	for (i = 0; i < n; i++)
	{
		json_array_get_string(arr, i, item, charsmax(item));
		if (item[0])
			ArrayPushString(out, item);
	}
	json_free(arr);
}

/* Palette lookup by name ("human","zombie","reward","warning","neutral"). Returns true if found. */
stock bool:zpru_color_by_name(const name[], &r, &g, &b)
{
	/* no static array here: an unused stock with one crashes some compiler builds */
	new ZpruColor:color;
	if (equali(name, "human"))
		color = ZPRU_COLOR_HUMAN;
	else if (equali(name, "zombie"))
		color = ZPRU_COLOR_ZOMBIE;
	else if (equali(name, "reward"))
		color = ZPRU_COLOR_REWARD;
	else if (equali(name, "warning"))
		color = ZPRU_COLOR_WARNING;
	else if (equali(name, "neutral"))
		color = ZPRU_COLOR_NEUTRAL;
	else
		return false;
	return bool:zpru_ui_color(color, r, g, b);
}

/* Palette colour by name as an enum value (for zpru_hud_set); fallback when the name is unknown. */
stock ZpruColor:zpru_color_index(const name[], ZpruColor:fallback)
{
	if (equali(name, "human"))
		return ZPRU_COLOR_HUMAN;
	if (equali(name, "zombie"))
		return ZPRU_COLOR_ZOMBIE;
	if (equali(name, "reward"))
		return ZPRU_COLOR_REWARD;
	if (equali(name, "warning"))
		return ZPRU_COLOR_WARNING;
	if (equali(name, "neutral"))
		return ZPRU_COLOR_NEUTRAL;
	return fallback;
}

stock zpru_alive_count()
{
	new n, max = get_maxplayers();
	for (new id = 1; id <= max; id++)
	{
		if (is_user_alive(id))
			n++;
	}
	return n;
}

/* Index of a random alive player, or -1. */
stock zpru_random_alive()
{
	new n = zpru_alive_count();
	if (n < 1)
		return -1;
	new pick = random_num(1, n), seen, max = get_maxplayers();
	for (new id = 1; id <= max; id++)
	{
		if (is_user_alive(id) && ++seen == pick)
			return id;
	}
	return -1;
}

/* Soft full-screen colour flash. target 0 = everybody. alpha 0 = nothing. */
stock zpru_screen_flash(target, r, g, b, alpha, Float:fade = 1.0, Float:hold = 0.5)
{
	if (alpha < 1)
		return;
	message_begin(target ? MSG_ONE_UNRELIABLE : MSG_BROADCAST, get_user_msgid("ScreenFade"), _, target);
	write_short(floatround(fade * 4096.0));
	write_short(floatround(hold * 4096.0));
	write_short(0x0000);
	write_byte(r);
	write_byte(g);
	write_byte(b);
	write_byte(min(alpha, 255));
	message_end();
}
