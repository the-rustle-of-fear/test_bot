/*
 * ZPRU Class: Rat (Гнида/Крыса)
 * Зомби-класс, который выглядит как человек. 
 * Оповещает о появлении. Может быть атакован всеми.
 */
#include <amxmodx>
#include <fun>
#include <fakemeta>
#include <hamsandwich>
#include <cs_player_models_api>
#include <cs_ham_bots_api>   
#include <zp50_core>
#include <zp50_class_zombie>
#include <zpru>

#define PLUGIN_ID	"class_rat"
#define LIBRARY		"zpru_class_rat"

new g_ClassId = -1
new g_MaxPlayers
new const g_HumanModels[][] = { "urban", "gsg9", "sas", "gign", "spetsnaz" }

public plugin_natives()
{
	register_library(LIBRARY)
	register_native("zpru_rat_give", "_native_rat_give")
	register_native("zpru_rat_is_rat", "_native_is_rat")
}

public plugin_precache()
{
	register_plugin("ZPRU Class: Rat", ZPRU_VERSION_STR, "ZPRU")
	g_MaxPlayers = get_maxplayers()
	
	// Регистрируем класс с человеческим именем и моделью по умолчанию
	g_ClassId = zp_class_zombie_register("Rat", "Look like a human", 500, 1.0, 1.0)
}

public plugin_init()
{
	RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage")
	RegisterHamBots(Ham_TakeDamage, "fw_TakeDamage")
}

public zp_fw_core_infect_post(id, attacker)
{
	if (zp_class_zombie_get_current(id) == g_ClassId)
	{
		// Выдаем случайную человеческую модель
		new model[32]
		copy(model, charsmax(model), g_HumanModels[random_num(0, sizeof g_HumanModels - 1)])
		cs_set_player_model(id, model)
		
		// Оповещение
		new name[32]
		get_user_name(id, name, charsmax(name))
		client_print(0, print_chat, "[СЕРВЕР] На сервере появилась ГНИДА (%s)!", name)
	}
}

// Хук урона: Гнида получает урон от всех, и сама может бить всех
public fw_TakeDamage(victim, inflictor, attacker, Float:damage, damage_type)
{
	if (victim == attacker || !is_user_alive(attacker) || !is_user_alive(victim)) return HAM_IGNORED

	// Если жертва - Гнида, или атакующий - Гнида
	if (zp_class_zombie_get_current(victim) == g_ClassId || zp_class_zombie_get_current(attacker) == g_ClassId)
	{
		// ZP по умолчанию блокирует урон между зомби. Мы разрешаем его.
		return HAM_HANDLED
	}
	return HAM_IGNORED
}

// Натив для подарков
public _native_rat_give(plugin, params)
{
	new id = get_param(1)
	if (id < 1 || id > g_MaxPlayers || !is_user_alive(id)) return 0
	zp_class_zombie_set_next(id, g_ClassId)
	zp_core_force_infect(id)
	return 1
}

public _native_is_rat(plugin, params)
{
	new id = get_param(1)
	if (id < 1 || id > g_MaxPlayers) return 0
	return (zp_class_zombie_get_current(id) == g_ClassId) ? 1 : 0
}