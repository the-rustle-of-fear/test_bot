#include <amxmodx>
#include <fakemeta>
#include <hamsandwich>
#include <cs_ham_bots_api>
#include <zp50_core>

new cvar_zombie_defense

public plugin_init()
{
	register_plugin("[ZPRU] Zombie Damage", "1.0", "ZPRU")
	cvar_zombie_defense = register_cvar("zp_zombie_defense", "0.75")
	
	RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage")
	RegisterHamBots(Ham_TakeDamage, "fw_TakeDamage")
}

public fw_TakeDamage(victim, inflictor, attacker, Float:damage, damage_type)
{
	if (victim == attacker || !is_user_alive(attacker) || !is_user_alive(victim))
		return HAM_IGNORED
	
	// Не мешаем Knifer-режиму — там урон меняет zpru_mode_knifer
	if (get_cvar_num("zpru_knifer_active"))
		return HAM_IGNORED;
	
	// Если активен Armed Plague или FFA - не трогаем урон, пусть проходит как есть
	if (get_cvar_num("zpru_armed_active") || get_cvar_num("zpru_ffa_active"))
		return HAM_IGNORED

	// Стандартная защита зомби от ZP
	if (zp_core_is_zombie(victim) && !zp_core_is_zombie(attacker))
	{
		SetHamParamFloat(4, damage * get_pcvar_float(cvar_zombie_defense))
		return HAM_HANDLED
	}
	return HAM_IGNORED
}