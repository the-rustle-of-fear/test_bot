/*
 * ZPRU No Crosshair (Fixed)
 */
#include <amxmodx>
#include <amxmisc>
#include <zp50_core>
#include <zp50_gamemodes>
#include <zpru>

#define PLUGIN_ID	"nocrosshair"
#define HIDE_CROSSHAIR	(1 << 6)

new bool:g_Zombies = true, bool:g_Humans = false;
new g_MsgHideWeapon, g_MaxPlayers;
new bool:g_Force[33];

public plugin_init()
{
	register_plugin("ZPRU No Crosshair", ZPRU_VERSION_STR, "ZPRU");
	zpru_register_lang(PLUGIN_ID);
	
	g_MaxPlayers = get_maxplayers();
	g_MsgHideWeapon = get_user_msgid("HideWeapon");
	register_message(g_MsgHideWeapon, "msg_hideweapon");
	register_event("ResetHUD", "ev_reset", "b");

	zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

bool:wants_hide(id)
{
	if (!is_user_connected(id)) return false;
	if (g_Force[id]) return true;
	
	// Если игрок - зомби
	if (zp_core_is_zombie(id))
	{
		// Проверяем, стреляет ли он из оружия прямо сейчас (если да - прицел нужен)
		new weapon = get_user_weapon(id);
		if (weapon != CSW_KNIFE && weapon != CSW_HEGRENADE)
			return false;
			
		return g_Zombies;
	}
	
	return g_Humans;
}

public msg_hideweapon(msg_id, msg_dest, id)
{
	if (id < 1 || id > g_MaxPlayers || !wants_hide(id))
		return PLUGIN_CONTINUE;
	set_msg_arg_int(1, ARG_BYTE, get_msg_arg_int(1) | HIDE_CROSSHAIR);
	return PLUGIN_CONTINUE;
}

public ev_reset(id) { remove_task(id + 100); set_task(0.1, "task_apply", id + 100); }
public task_apply(taskid) {
	new id = taskid - 100;
	if (is_user_alive(id)) {
		message_begin(MSG_ONE, g_MsgHideWeapon, _, id);
		write_byte(wants_hide(id) ? HIDE_CROSSHAIR : 0);
		message_end();
	}
}
// ... остальные функции (test_cmd, zp_fw_core_spawn_post и т.д.) оставь без изменений ...