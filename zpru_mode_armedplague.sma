/*================================================================================
	[ZPRU] Режим «Вооружённая Чума» v2.7 (Fix compile + damage + virus)
================================================================================*/
#include <amxmodx>
#include <fun>
#include <cstrike>
#include <fakemeta>
#include <fakemeta_util>
#include <hamsandwich>
#include <cs_teams_api>
#include <cs_weap_restrict_api>
#include <cs_player_models_api>
#include <zp50_core>
#include <zp50_gamemodes>
#include <zpru_mode>

#define PLUGIN_ID		"mode_armedplague"
#define TASK_ARM		4100
#define TASK_RESPAWN	4200
#define TASK_STATUS		4300
#define ID_RESPAWN		(taskid - TASK_RESPAWN)

// Приведение типов _: убирает warning 213
const ZOMBIE_BASE_BITSUM = (1<<CSW_KNIFE)|(1<<CSW_HEGRENADE)|(1<<CSW_FLASHBANG)|(1<<CSW_SMOKEGRENADE)
new const g_HeModel[] = "models/w_hegrenade.mdl"

new g_ModeId = ZP_INVALID_GAME_MODE
new g_ModeActive
new g_MaxPlayers
new g_ZpName[32] = "Armed Plague Mode"
new g_Chance = 14, g_MinPlayers = 4
new Float:g_Ratio = 0.5
new g_HumanHp = 250, g_ZombieHp = 250
new g_FlashAlpha = 80
new g_FxColor[3]
new Array:g_PrimaryPool, Array:g_SecondaryPool, Array:g_Sounds
new cvar_swap_h2z, cvar_swap_z2h

public plugin_precache()
{
	register_plugin("ZPRU Mode: Armed Plague", ZPRU_VERSION_STR, "ZPRU")
	g_MaxPlayers = get_maxplayers()
	g_PrimaryPool = ArrayCreate(32)
	g_SecondaryPool = ArrayCreate(32)
	g_Sounds = ArrayCreate(64)
	zpru_ui_color(ZPRU_COLOR_WARNING, g_FxColor[0], g_FxColor[1], g_FxColor[2])

	cvar_swap_h2z = register_cvar("zpru_armed_swap_h2z", "35")
	cvar_swap_z2h = register_cvar("zpru_armed_swap_z2h", "30")

	new JSON:j = zpru_cfg_load(PLUGIN_ID)
	if (j != Invalid_JSON && json_is_object(j))
	{
		zpru_cfg_str(j, "zp_name", g_ZpName, charsmax(g_ZpName))
		zpru_cfg_int(j, "chance", g_Chance)
		zpru_cfg_int(j, "min_players", g_MinPlayers)
		zpru_cfg_float(j, "mode.zombie_ratio", g_Ratio)
		zpru_cfg_int(j, "mode.human_hp", g_HumanHp)
		zpru_cfg_int(j, "mode.zombie_hp", g_ZombieHp)
		zpru_cfg_int(j, "fx.start_flash_alpha", g_FlashAlpha)
		zpru_cfg_list(j, "weapons.primary_pool", g_PrimaryPool)
		zpru_cfg_list(j, "weapons.secondary_pool", g_SecondaryPool)
		zpru_cfg_list(j, "start_sounds", g_Sounds)
		json_free(j)
	}

	if (!ArraySize(g_PrimaryPool))
	{
		ArrayPushString(g_PrimaryPool, "ak47")
		ArrayPushString(g_PrimaryPool, "m4a1")
	}
	if (!ArraySize(g_SecondaryPool))
	{
		ArrayPushString(g_SecondaryPool, "glock18")
		ArrayPushString(g_SecondaryPool, "usp")
	}

	zpru_mode_precache_sounds(g_Sounds)
	g_ModeId = zp_gamemodes_register(g_ZpName)
}

public plugin_init()
{
	// Убрали RegisterHamBots (вызывал ошибку), обычный RegisterHam хукает ботов в ReGameDLL
	RegisterHam(Ham_Killed, "player", "fw_Killed_Post", 1)
	RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage_Post", 1)
	register_forward(FM_SetModel, "fw_SetModel")
}

public zp_fw_gamemodes_choose_pre(game_mode_id, skipchecks)
{
	if (game_mode_id != g_ModeId) return PLUGIN_CONTINUE;
	return zpru_mode_roll(g_Chance, g_MinPlayers, skipchecks)
}

public zp_fw_gamemodes_start(game_mode_id)
{
	if (game_mode_id != g_ModeId) return
	g_ModeActive = true
	zp_gamemodes_set_allow_infect(false)
	set_cvar_num("zpru_armed_active", 1)

	new alive[33], count = 0, id
	for (id = 1; id <= g_MaxPlayers; id++)
		if (is_user_alive(id)) alive[count++] = id
	if (count < 2) return

	for (id = count - 1; id > 0; id--)
	{
		new r = random_num(0, id), tmp = alive[id]
		alive[id] = alive[r]
		alive[r] = tmp
	}

	new zcount = floatround(float(count) * g_Ratio, floatround_ceil)
	if (zcount < 1) zcount = 1
	if (zcount >= count) zcount = count - 1
	
	for (id = 0; id < zcount; id++) zp_core_force_infect(alive[id])
	
	for (id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_alive(id)) continue
		if (zp_core_is_zombie(id)) cs_set_player_team(id, CS_TEAM_T)
		else cs_set_player_team(id, CS_TEAM_CT)
	}

	set_task(0.5, "task_arm_all")
	set_task(1.0, "task_status", TASK_STATUS, _, _, "b")
	
	if (ArraySize(g_Sounds)) zpru_mode_play_sound(g_Sounds)
	zpru_screen_flash(0, g_FxColor[0], g_FxColor[1], g_FxColor[2], g_FlashAlpha)
	client_print(0, print_center, "ВООРУЖЁННАЯ ЧУМА!^nВсе получают винтовку, пистолет и гранаты.")
}

public zp_fw_gamemodes_end(game_mode_id)
{
	if (game_mode_id != g_ModeId) return
	g_ModeActive = false
	set_cvar_num("zpru_armed_active", 0)
	remove_task(TASK_STATUS)
}

public task_arm_all()
{
	for (new id = 1; id <= g_MaxPlayers; id++)
	{
		if (is_user_alive(id)) apply_gear(id)
	}
}

apply_gear(id)
{
	// ИСПРАВЛЕНО: Очищаем инвентарь (убирает "3 пистолета")
	strip_user_weapons(id)
	give_item(id, "weapon_knife")

	new bool:is_zombie = zp_core_is_zombie(id)
	new bitsum = _:ZOMBIE_BASE_BITSUM // Приведение _: убирает warning
	new wname[32], wgive[32], wid, ent

	// 1. Основное оружие
	if (ArraySize(g_PrimaryPool) > 0)
	{
		ArrayGetString(g_PrimaryPool, random_num(0, ArraySize(g_PrimaryPool) - 1), wname, charsmax(wname))
		trim(wname)
		if (containi(wname, "weapon_") == 0) formatex(wgive, charsmax(wgive), "%s", wname)
		else formatex(wgive, charsmax(wgive), "weapon_%s", wname)
		wid = get_weaponid(wgive)
		if (wid > 0)
		{
			ent = fm_give_item(id, wgive)
			if (ent > 0) cs_set_weapon_ammo(ent, 30)
			cs_set_user_bpammo(id, wid, 255)
			bitsum |= (1 << wid)
			engclient_cmd(id, wgive)
		}
	}

	// 2. Пистолет
	if (ArraySize(g_SecondaryPool) > 0)
	{
		ArrayGetString(g_SecondaryPool, random_num(0, ArraySize(g_SecondaryPool) - 1), wname, charsmax(wname))
		trim(wname)
		if (containi(wname, "weapon_") == 0) formatex(wgive, charsmax(wgive), "%s", wname)
		else formatex(wgive, charsmax(wgive), "weapon_%s", wname)
		wid = get_weaponid(wgive)
		if (wid > 0)
		{
			ent = fm_give_item(id, wgive)
			if (ent > 0) cs_set_weapon_ammo(ent, 20)
			cs_set_user_bpammo(id, wid, 255)
			bitsum |= (1 << wid)
		}
	}

	// 3. Ограничения
	if (is_zombie)
	{
		cs_set_player_weap_restrict(id, true, bitsum, CSW_KNIFE)
		set_user_health(id, g_ZombieHp)
	}
	else
	{
		set_user_health(id, g_HumanHp)
	}

	// 4. Гранаты
	give_item(id, "weapon_hegrenade")
	give_item(id, "weapon_flashbang")
	give_item(id, "weapon_smokegrenade")
}

/*================ ФИКС 1: Принудительный урон от зомби ================*/
public fw_TakeDamage_Post(victim, inflictor, attacker, Float:damage, damage_type)
{
	if (!g_ModeActive) return
	if (victim == attacker || !is_user_alive(attacker) || !is_user_alive(victim)) return
	if (!zp_core_is_zombie(attacker) || zp_core_is_zombie(victim)) return
	
	// Если ZP заблокировал урон (damage = 0), наносим вручную
	if (damage < 5.0 && (damage_type & DMG_BULLET))
	{
		new weapon = get_user_weapon(attacker)
		new Float:new_damage = 25.0
		switch (weapon)
		{
			case CSW_AWP: new_damage = 115.0
			case CSW_AK47: new_damage = 36.0
			case CSW_M4A1: new_damage = 33.0
			case CSW_SG552: new_damage = 34.0
			case CSW_AUG: new_damage = 32.0
			case CSW_GALIL: new_damage = 30.0
			case CSW_FAMAS: new_damage = 30.0
			case CSW_DEAGLE: new_damage = 60.0
			case CSW_GLOCK18: new_damage = 25.0
			case CSW_USP: new_damage = 30.0
		}
		ExecuteHamB(Ham_TakeDamage, victim, inflictor, attacker, new_damage, damage_type)
	}
}

/*================ ФИКС 2: Блокировка вируса (как в Бомбардире) ================*/
public fw_SetModel(ent, const model[])
{
	if (!g_ModeActive) return FMRES_IGNORED
	if (!pev_valid(ent) || !equal(model, g_HeModel)) return FMRES_IGNORED
	
	new Float:dmgtime
	pev(ent, pev_dmgtime, dmgtime)
	if (dmgtime == 0.0) return FMRES_IGNORED
	
	new owner = pev(ent, pev_owner)
	if (owner < 1 || owner > g_MaxPlayers || !zp_core_is_zombie(owner)) return FMRES_IGNORED
	
	// Это HE-граната от зомби в нашем режиме. Блокируем вирус.
	engfunc(EngFunc_SetModel, ent, g_HeModel)
	return FMRES_SUPERCEDE
}

/*================ HUD и смерть ================*/
public task_status()
{
	if (!g_ModeActive) return
	new zcount, hcount
	for (new id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_alive(id)) continue
		if (zp_core_is_zombie(id)) zcount++
		else hcount++
	}
	
	set_hudmessage(g_FxColor[0], g_FxColor[1], g_FxColor[2], -1.0, 0.05, 0, 0.0, 1.0, 1.2, 0.0, -1)
	show_hudmessage(0, "Вооружённая Чума | Зомби: %d | Люди: %d", zcount, hcount)
}

public fw_Killed_Post(victim, attacker, shouldgib)
{
	if (!g_ModeActive || victim == attacker || !is_user_connected(attacker)) return

	if (!zp_core_is_zombie(victim) && zp_core_is_zombie(attacker))
	{
		if (random_num(1, 100) <= get_pcvar_num(cvar_swap_h2z) && zp_core_get_human_count() >= 1)
		{
			client_print(victim, print_chat, "[Чума] Ты возродишься зомби через 3 сек...")
			set_task(3.0, "task_back_as_zombie", victim + TASK_RESPAWN)
		}
	}
	else if (zp_core_is_zombie(victim) && !zp_core_is_zombie(attacker))
	{
		if (random_num(1, 100) <= get_pcvar_num(cvar_swap_z2h) && zp_core_get_zombie_count() >= 1)
		{
			client_print(victim, print_chat, "[Чума] Ты возродишься человеком через 4 сек...")
			set_task(4.0, "task_back_as_human", victim + TASK_RESPAWN)
		}
	}
}

public task_back_as_zombie(taskid)
{
	new id = ID_RESPAWN
	if (!g_ModeActive || !is_user_connected(id) || is_user_alive(id)) return
	zp_core_respawn_as_zombie(id, true)
	ExecuteHamB(Ham_CS_RoundRespawn, id)
}

public task_back_as_human(taskid)
{
	new id = ID_RESPAWN
	if (!g_ModeActive || !is_user_connected(id) || is_user_alive(id)) return
	zp_core_respawn_as_zombie(id, false)
	ExecuteHamB(Ham_CS_RoundRespawn, id)
}