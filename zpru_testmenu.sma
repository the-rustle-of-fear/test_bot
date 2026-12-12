/*
 * ZPRU Test Menu
 * One menu (key F4 for admins, or /ztest, or console zpru_testmenu) that lists the test command of every
 * ZPRU plugin. It reads the test registry of zpru_core, so any plugin that calls zpru_register_test_cmd()
 * shows up here without touching this file. Game-mode tests also get a "Start" entry.
 * Config : configs/zpru_custom/testmenu.json
 * Lang   : data/lang/zpru_custom/zpru_testmenu.txt
 * Test   : zpru_test_testmenu
 * Load order: after zpru_core.
 */
#include <amxmodx>
#include <amxmisc>
#include <zpru>

#define PLUGIN_ID	"testmenu"
#define TASK_BIND	100

/* cosmetic timing only (not balance): wait until the admin flags are loaded before binding the key */
const Float:BIND_DELAY = 5.0;

/* ---- config (defaults are used when testmenu.json or a key is missing) ---- */
new g_BindKey[16] = "F4";
new g_ChatCmd[24] = "/ztest";
new g_ModePrefix[32] = "zpru_test_mode_";
new g_StartArg[16] = "start";
new bool:g_CfgOk;

new g_Access;
new g_Bound;

public plugin_init()
{
	register_plugin("ZPRU Test Menu", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);
	load_config();

	g_Access = zpru_test_access();
	register_concmd("zpru_testmenu", "cmd_open", g_Access, "ZPRU_TESTMENU_CMD_OPEN", -1, true);

	if (g_ChatCmd[0])
	{
		new cmd[40];
		formatex(cmd, charsmax(cmd), "say %s", g_ChatCmd);
		register_clcmd(cmd, "cmd_chat");
		formatex(cmd, charsmax(cmd), "say_team %s", g_ChatCmd);
		register_clcmd(cmd, "cmd_chat");
	}

	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

load_config()
{
	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j == Invalid_JSON || !json_is_object(j))
	{
		if (j != Invalid_JSON)
			json_free(j);
		log_amx("%L", LANG_SERVER, "ZPRU_TESTMENU_LOG_NOCONF", "testmenu.json");
		return;
	}
	g_CfgOk = true;
	zpru_cfg_str(j, "bind_key", g_BindKey, charsmax(g_BindKey));
	zpru_cfg_str(j, "chat_command", g_ChatCmd, charsmax(g_ChatCmd));
	zpru_cfg_str(j, "mode_prefix", g_ModePrefix, charsmax(g_ModePrefix));
	zpru_cfg_str(j, "start_arg", g_StartArg, charsmax(g_StartArg));
	json_free(j);
}

/* ------------------------------------------------------------------- access */

has_access(id)
{
	return ((get_user_flags(id) & g_Access) == g_Access) ? 1 : 0;
}

/* admins get the F4 key bound a few seconds after joining */
public client_putinserver(id)
{
	if (!g_BindKey[0] || is_user_bot(id) || is_user_hltv(id))
		return;
	set_task(BIND_DELAY, "task_bind", id + TASK_BIND);
}

public client_disconnected(id)
{
	remove_task(id + TASK_BIND);
}

public task_bind(taskid)
{
	new id = taskid - TASK_BIND;
	if (!is_user_connected(id) || !has_access(id))
		return;
	client_cmd(id, "bind ^"%s^" zpru_testmenu", g_BindKey);
	g_Bound++;
}

/* ----------------------------------------------------------------- commands */

public cmd_open(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;
	open_menu(id);
	return PLUGIN_HANDLED;
}

public cmd_chat(id)
{
	if (!has_access(id))
		return PLUGIN_CONTINUE;
	open_menu(id);
	return PLUGIN_HANDLED;
}

/* ---------------------------------------------------------------------- menu */

open_menu(id)
{
	new count = zpru_testmenu_count();
	if (count < 1)
	{
		client_print(id, print_chat, "%L", id, "ZPRU_TESTMENU_EMPTY");
		return;
	}

	new title[64], label[96], sub[128], pid[32], key[64], cmd[64], full[64], i;
	formatex(title, charsmax(title), "\y%L", id, "ZPRU_TESTMENU_TITLE");
	new menu = menu_create(title, "menu_handler");

	for (i = 0; i < count; i++)
	{
		if (!zpru_testmenu_get(i, pid, charsmax(pid), key, charsmax(key), cmd, charsmax(cmd)))
			continue;

		formatex(label, charsmax(label), "%L", id, key);
		menu_additem(menu, label, cmd);

		/* a game-mode test also gets a "start this mode" entry */
		if (g_ModePrefix[0] && g_StartArg[0] && containi(cmd, g_ModePrefix) == 0)
		{
			formatex(sub, charsmax(sub), "\r%L", id, "ZPRU_TESTMENU_START", label);
			formatex(full, charsmax(full), "%s %s", cmd, g_StartArg);
			menu_additem(menu, sub, full);
		}
	}

	new text[24];
	formatex(text, charsmax(text), "%L", id, "ZPRU_TESTMENU_BACK");
	menu_setprop(menu, MPROP_BACKNAME, text);
	formatex(text, charsmax(text), "%L", id, "ZPRU_TESTMENU_NEXT");
	menu_setprop(menu, MPROP_NEXTNAME, text);
	formatex(text, charsmax(text), "%L", id, "ZPRU_TESTMENU_CLOSE");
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

	new info[64], name[8], access, callback;
	menu_item_getinfo(menu, item, access, info, charsmax(info), name, charsmax(name), callback);
	menu_destroy(menu);

	if (!has_access(id))
		return PLUGIN_HANDLED;

	client_cmd(id, "%s", info);
	client_print(id, print_chat, "%L", id, "ZPRU_TESTMENU_RAN", info);
	return PLUGIN_HANDLED;
}

/* ---------------------------------------------------------------- test cmd */

yesno(id, bool:value, out[], len)
{
	if (value)
		formatex(out, len, "%L", id, "ZPRU_TESTMENU_YES");
	else
		formatex(out, len, "%L", id, "ZPRU_TESTMENU_NO");
}

public cmd_test(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED;

	new yn[24], pid[32], key[64], cmd[64], i, n = zpru_testmenu_count();

	console_print(id, "%L", id, "ZPRU_TESTMENU_T_HEADER", ZPRU_VERSION_STR);
	yesno(id, g_CfgOk, yn, charsmax(yn));
	console_print(id, "%L", id, "ZPRU_TESTMENU_T_JSON", yn);
	console_print(id, "%L", id, "ZPRU_TESTMENU_T_KEYS", g_BindKey, g_ChatCmd, g_Bound);
	console_print(id, "%L", id, "ZPRU_TESTMENU_T_MODES", g_ModePrefix, g_StartArg);
	console_print(id, "%L", id, "ZPRU_TESTMENU_T_REG", n);
	for (i = 0; i < n; i++)
	{
		if (zpru_testmenu_get(i, pid, charsmax(pid), key, charsmax(key), cmd, charsmax(cmd)))
			console_print(id, "%L", id, "ZPRU_TESTMENU_T_ITEM", pid, cmd);
	}
	return PLUGIN_HANDLED;
}
