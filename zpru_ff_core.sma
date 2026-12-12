/*
 * ZPRU FF Core - перехват дружеского урона + система "Меток".
 * Должен загружаться ДО zp50_core.amxx.
 * Без IsRat: "Гнида" теперь реализуется через zpru_target_set, а не через отдельный класс.
 */
#include <amxmodx>
#include <amxmisc>
#include <hamsandwich>
#include <cstrike>
#include <fun>

#define LIBRARY "zpru_ff_core"

new g_pFriendlyFire;
new g_pTKpunish;
new g_pAutokick;
new g_pFFAActive;

new bool:g_InTrace = false;
new bool:g_InHook = false;
new bool:g_IsTarget[33];

public plugin_natives()
{
	register_library(LIBRARY);
	register_native("zpru_target_set",       "_native_target_set");
	register_native("zpru_target_remove",    "_native_target_remove");
	register_native("zpru_target_is",        "_native_target_is");
	register_native("zpru_target_clear_all", "_native_target_clear_all");
}

public plugin_init()
{
	register_plugin("ZPRU FF Core", "1.6", "ZPRU");

	g_pFriendlyFire = get_cvar_pointer("mp_friendlyfire");
	g_pTKpunish     = get_cvar_pointer("mp_tkpunish");
	g_pAutokick     = get_cvar_pointer("mp_autokick");
	g_pFFAActive    = register_cvar("zpru_ffa_active", "0", FCVAR_SPONLY);

	RegisterHam(Ham_TraceAttack, "player", "fw_TraceAttack");
	RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage");
	RegisterHam(Ham_Killed, "player", "fw_Killed_Post", 1);

	register_concmd("zpru_target", "cmd_target_player", ADMIN_RCON, "<ник> [секунды]");
	register_clcmd("say /target", "cmd_target_say");

	register_logevent("ev_RoundEnd", 2, "1=Round_End");
	register_event("HLTV", "ev_NewRound", "a", "1=0", "2=0");
	set_task(0.5, "task_force_cvars", 5500, _, _, "b");
}

public plugin_cfg()
{
	set_cvar_num("mp_tkpunish", 0);
	set_cvar_num("mp_autokick", 0);
	set_cvar_num("mp_friendlyfire", 0);   // В обычных раундах FF выключен
}

public ev_NewRound()
{
	// Жесткий сброс в начале КАЖДОГО раунда
	ClearAllTargets();
	if (get_pcvar_num(g_pFFAActive)) set_pcvar_num(g_pFFAActive, 0);
	if (g_pFriendlyFire) set_pcvar_num(g_pFriendlyFire, 0);
}

public ev_RoundEnd()
{
	ClearAllTargets();
}

public task_force_cvars()
{
	new bool:need_ff = false;
	
	if (get_pcvar_num(g_pFFAActive))
		need_ff = true;
	else
	{
		for (new id = 1; id <= 32; id++)
			if (g_IsTarget[id]) { need_ff = true; break; }
	}
	
	if (g_pFriendlyFire) set_pcvar_num(g_pFriendlyFire, need_ff ? 1 : 0);
	if (g_pTKpunish)     set_pcvar_num(g_pTKpunish, 0);
	if (g_pAutokick)     set_pcvar_num(g_pAutokick, 0);
}

ClearAllTargets()
{
	for (new id = 1; id <= 32; id++)
	{
		g_IsTarget[id] = false;
		remove_task(id + 8000);
	}
}

/* -------------------- НАТИВЫ -------------------- */

public _native_target_set(plugin, params)
{
	new id = get_param(1);
	new Float:seconds = get_param_f(2);
	if (id < 1 || id > 32) return 0;
	g_IsTarget[id] = true;
	if (seconds > 0.0)
	{
		remove_task(id + 8000);
		set_task(seconds, "task_clear_target", id + 8000);
	}
	return 1;
}

public _native_target_remove(plugin, params)
{
	new id = get_param(1);
	if (id >= 1 && id <= 32)
	{
		g_IsTarget[id] = false;
		remove_task(id + 8000);
	}
	return 1;
}

public _native_target_is(plugin, params)
{
	new id = get_param(1);
	return (id >= 1 && id <= 32 && g_IsTarget[id]) ? 1 : 0;
}

public _native_target_clear_all(plugin, params)
{
	ClearAllTargets();
	return 1;
}

public task_clear_target(taskid)
{
	new id = taskid - 8000;
	if (id >= 1 && id <= 32)
		g_IsTarget[id] = false;
}

/* -------------------- АДМИН-КОМАНДЫ -------------------- */

public cmd_target_player(id, level, cid)
{
	if (!cmd_access(id, level, cid, 2)) return PLUGIN_HANDLED;

	new arg1[32];
	read_argv(1, arg1, charsmax(arg1));

	new player = cmd_target(id, arg1, CMDTARGET_ALLOW_SELF);
	if (!player)
	{
		console_print(id, "Игрок не найден.");
		return PLUGIN_HANDLED;
	}

	new sec_str[16];
	read_argv(2, sec_str, charsmax(sec_str));
	new Float:seconds = str_to_float(sec_str);

	g_IsTarget[player] = true;
	if (seconds > 0.0)
	{
		remove_task(player + 8000);
		set_task(seconds, "task_clear_target", player + 8000);
	}

	new name[32];
	get_user_name(player, name, charsmax(name));
	client_print(0, print_chat, "[СЕРВЕР] %s стал уязвимым!", name);
	return PLUGIN_HANDLED;
}

public cmd_target_say(id)
{
	if (!(get_user_flags(id) & ADMIN_RCON)) return PLUGIN_HANDLED;

	new arg[32];
	read_argv(1, arg, charsmax(arg));
	if (arg[0] == '/' || arg[0] == '!')
		read_argv(2, arg, charsmax(arg));

	if (!arg[0])
	{
		client_print(id, print_chat, "Использование: /target <ник>");
		return PLUGIN_HANDLED;
	}

	new player = cmd_target(id, arg, CMDTARGET_ALLOW_SELF);
	if (!player)
	{
		client_print(id, print_chat, "[СЕРВЕР] Не найден.");
		return PLUGIN_HANDLED;
	}

	g_IsTarget[player] = true;

	new name[32];
	get_user_name(player, name, charsmax(name));
	client_print(0, print_chat, "[СЕРВЕР] %s стал уязвимым!", name);
	return PLUGIN_HANDLED;
}

/* -------------------- ЛОГИКА УРОНА -------------------- */

bool:IsDamageAllowed(victim, attacker)
{
	if (!is_user_connected(attacker) || !is_user_alive(victim) || !is_user_alive(attacker))
		return false;

	// FFA — все против всех
	if (get_pcvar_num(g_pFFAActive))
		return true;

	// Метка "уязвимый" — урон по жертве проходит
	if (g_IsTarget[victim])
		return true;

	// В обычном раунде — не вмешиваемся, пусть ZP сам решает
	return false;
}

public fw_TraceAttack(victim, attacker, Float:damage, Float:direction[3], tracehandle, damage_bits)
{
	if (g_InTrace) return HAM_IGNORED;
	if (attacker < 1 || attacker > 32 || victim == attacker) return HAM_IGNORED;

	// Вмешиваемся только в FFA или при метке
	if (!get_pcvar_num(g_pFFAActive) && !g_IsTarget[victim])
		return HAM_IGNORED;  // Пусть ZP разбирается

	g_InTrace = true;
	if (g_pFriendlyFire) set_pcvar_num(g_pFriendlyFire, 1);
	ExecuteHam(Ham_TraceAttack, victim, attacker, damage, direction, tracehandle, damage_bits);
	g_InTrace = false;
	return HAM_SUPERCEDE;
}

public fw_TakeDamage(victim, inflictor, attacker, Float:damage, damage_bits)
{
	if (g_InHook) return HAM_IGNORED;
	if (attacker < 1 || attacker > 32 || victim == attacker) return HAM_IGNORED;

	// Вмешиваемся только в FFA или при метке
	if (!get_pcvar_num(g_pFFAActive) && !g_IsTarget[victim])
		return HAM_IGNORED;  // Пусть ZP разбирается

	g_InHook = true;
	if (g_pFriendlyFire) set_pcvar_num(g_pFriendlyFire, 1);
	ExecuteHam(Ham_TakeDamage, victim, inflictor, attacker, damage, damage_bits);
	g_InHook = false;
	return HAM_SUPERCEDE;
}

public fw_Killed_Post(victim, attacker, shouldgib)
{
	if (attacker < 1 || attacker > 32 || victim == attacker) return;
	if (!get_pcvar_num(g_pFFAActive)) return;

	if (get_user_team(attacker) == get_user_team(victim))
	{
		new money = cs_get_user_money(attacker);
		cs_set_user_money(attacker, money + 800, 1);
	}
}