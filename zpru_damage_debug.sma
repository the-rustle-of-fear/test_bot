#include <amxmodx>
#include <fakemeta>
#include <hamsandwich>

public plugin_init()
{
	register_plugin("ZPRU Damage Debug", "1.0", "ZPRU")
	RegisterHam(Ham_TraceAttack, "player", "fw_TraceAttack_Pre", 0)
	RegisterHam(Ham_TraceAttack, "player", "fw_TraceAttack_Post", 1)
	RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage_Pre", 0)
	RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage_Post", 1)
}

public fw_TraceAttack_Pre(victim, attacker, Float:damage, Float:direction[3], tracehandle, damagebits)
{
	if (attacker < 1 || attacker > 32 || victim < 1 || victim > 32) return HAM_IGNORED
	if (victim == attacker) return HAM_IGNORED
	if (!is_user_alive(attacker) || !is_user_alive(victim)) return HAM_IGNORED
	
	new msg[128]
	formatex(msg, charsmax(msg), "[DEBUG] TraceAttack: %d стреляет в %d, урон: %.1f", attacker, victim, damage)
	client_print(0, print_chat, msg)
	console_print(0, msg)
	
	return HAM_IGNORED
}

public fw_TraceAttack_Post(victim, attacker, Float:damage, Float:direction[3], tracehandle, damagebits)
{
	new msg[128]
	formatex(msg, charsmax(msg), "[DEBUG] TraceAttack_Post: урон после обработки: %.1f", damage)
	client_print(0, print_chat, msg)
	console_print(0, msg)
}

public fw_TakeDamage_Pre(victim, inflictor, attacker, Float:damage, damage_type)
{
	if (attacker < 1 || attacker > 32 || victim < 1 || victim > 32) return HAM_IGNORED
	if (victim == attacker) return HAM_IGNORED
	
	new msg[128]
	formatex(msg, charsmax(msg), "[DEBUG] TakeDamage: %d бьет %d, урон: %.1f", attacker, victim, damage)
	client_print(0, print_chat, msg)
	console_print(0, msg)
	
	return HAM_IGNORED
}

public fw_TakeDamage_Post(victim, inflictor, attacker, Float:damage, damage_type)
{
	new msg[128]
	formatex(msg, charsmax(msg), "[DEBUG] TakeDamage_Post: урон после: %.1f", damage)
	client_print(0, print_chat, msg)
	console_print(0, msg)
}