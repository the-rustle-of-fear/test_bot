#include <amxmodx>
#include <cstrike>
#include <fakemeta>
#include <hamsandwich>
#include <cs_ham_bots_api>
#include <zp50_core>

const PRIMARY_WEAPONS_BIT_SUM = (1<<CSW_SCOUT)|(1<<CSW_XM1014)|(1<<CSW_MAC10)|(1<<CSW_AUG)|(1<<CSW_UMP45)|(1<<CSW_SG550)|(1<<CSW_GALIL)|(1<<CSW_FAMAS)|(1<<CSW_AWP)|(1<<CSW_MP5NAVY)|(1<<CSW_M249)|(1<<CSW_M3)|(1<<CSW_M4A1)|(1<<CSW_TMP)|(1<<CSW_G3SG1)|(1<<CSW_SG552)|(1<<CSW_AK47)|(1<<CSW_P90)
const SECONDARY_WEAPONS_BIT_SUM = (1<<CSW_P228)|(1<<CSW_ELITE)|(1<<CSW_FIVESEVEN)|(1<<CSW_USP)|(1<<CSW_GLOCK18)|(1<<CSW_DEAGLE)

new cvar_drop, cvar_strip, cvar_block

public plugin_init()
{
	register_plugin("[ZPRU] Weapon Drop/Strip", "1.0", "ZPRU")
	cvar_drop = register_cvar("zp_zombie_drop_weapons", "3")
	cvar_strip = register_cvar("zp_zombie_strip_weapons", "0")
	cvar_block = register_cvar("zp_zombie_block_pickup", "1")

	RegisterHam(Ham_Touch, "weaponbox", "fw_TouchWeapon")
	RegisterHam(Ham_Touch, "armoury_entity", "fw_TouchWeapon")
	RegisterHam(Ham_Touch, "weapon_shield", "fw_TouchWeapon")
}

public zp_fw_core_infect(id, attacker)
{
	// Если Armed Plague - не выкидываем оружие
	if (get_cvar_num("zpru_armed_active")) return

	new drop = get_pcvar_num(cvar_drop)
	if (drop > 0) drop_weapons(id, drop)
	
	new strip = get_pcvar_num(cvar_strip)
	if (strip > 0) strip_weapons(id, strip)
}

public fw_TouchWeapon(weapon, id)
{
	// Если Armed Plague - разрешаем подбор
	if (get_cvar_num("zpru_armed_active")) return HAM_IGNORED

	if (get_pcvar_num(cvar_block) && is_user_alive(id) && zp_core_is_zombie(id))
		return HAM_SUPERCEDE
	
	return HAM_IGNORED
}

stock drop_weapons(id, dropwhat)
{
	new weapons[32], num_weapons
	get_user_weapons(id, weapons, num_weapons)
	
	for (new i = 0; i < num_weapons; i++)
	{
		new weaponid = weapons[i]
		if ((dropwhat == 1 && ((1<<weaponid) & PRIMARY_WEAPONS_BIT_SUM))
		|| (dropwhat == 2 && ((1<<weaponid) & SECONDARY_WEAPONS_BIT_SUM))
		|| (dropwhat == 3 && ((1<<weaponid) & (PRIMARY_WEAPONS_BIT_SUM | SECONDARY_WEAPONS_BIT_SUM))))
		{
			new wname[32]
			get_weaponname(weaponid, wname, charsmax(wname))
			engclient_cmd(id, "drop", wname)
		}
	}
}

stock strip_weapons(id, stripwhat)
{
	new weapons[32], num_weapons
	get_user_weapons(id, weapons, num_weapons)
	
	for (new i = 0; i < num_weapons; i++)
	{
		new weaponid = weapons[i]
		if ((stripwhat == 1 && ((1<<weaponid) & PRIMARY_WEAPONS_BIT_SUM))
		|| (stripwhat == 2 && ((1<<weaponid) & SECONDARY_WEAPONS_BIT_SUM))
		|| (stripwhat == 3 && ((1<<weaponid) & (PRIMARY_WEAPONS_BIT_SUM | SECONDARY_WEAPONS_BIT_SUM))))
		{
			new wname[32]
			get_weaponname(weaponid, wname, charsmax(wname))
			ham_strip_weapon(id, wname)
		}
	}
}

stock ham_strip_weapon(id, const weapon[])
{
	new weaponid = get_weaponid(weapon)
	if (!weaponid) return
	new ent = fm_find_ent_by_owner(-1, weapon, id)
	if (!ent) return
	ExecuteHamB(Ham_RemovePlayerItem, id, ent)
	ExecuteHamB(Ham_Item_Kill, ent)
	set_pev(id, pev_weapons, pev(id, pev_weapons) & ~(1<<weaponid))
}

stock fm_find_ent_by_owner(entity, const classname[], owner)
{
	while ((entity = engfunc(EngFunc_FindEntityByString, entity, "classname", classname)) && pev(entity, pev_owner) != owner) { }
	return entity
}