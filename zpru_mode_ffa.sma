#include <amxmodx>
#include <fun>
#include <cstrike>
#include <fakemeta>
#include <fakemeta_util>
#include <hamsandwich>
#include <cs_teams_api>
#include <cs_weap_restrict_api>
#include <zp50_core>
#include <zp50_gamemodes>
#include <zpru_mode>

#define PLUGIN_ID		"mode_ffa"
#define TASK_ARM		4100
#define TASK_STATUS		4300

new g_ModeId = ZP_INVALID_GAME_MODE
new g_MaxPlayers, g_ZpName[32] = "FFA Mode"
new g_Chance = 10, g_MinPlayers = 2
new bool:g_FriendlyFire = true
new g_HumanHp = 100, g_HumanArmor = 100
new Float:g_FlashAlpha = 80.0
new g_FxColor[3]
new Array:g_Weapons, Array:g_Sounds
new cvar_deathmatch
new g_pFFAActive;
new bool:g_EndingRound = false; /* Защита от многократного endround */

public plugin_precache()
{
	register_plugin("ZPRU Mode: FFA", ZPRU_VERSION_STR, "ZPRU");
	g_MaxPlayers = get_maxplayers();
	g_Weapons = ArrayCreate(32);
	g_Sounds = ArrayCreate(64);
	zpru_ui_color(ZPRU_COLOR_WARNING, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
	cvar_deathmatch = get_cvar_pointer("zp_deathmatch");
	g_pFFAActive = get_cvar_pointer("zpru_ffa_active");

	new JSON:j = zpru_cfg_load(PLUGIN_ID);
	if (j != Invalid_JSON && json_is_object(j))
	{
		zpru_cfg_str(j, "zp_name", g_ZpName, charsmax(g_ZpName));
		zpru_cfg_int(j, "chance", g_Chance);
		zpru_cfg_int(j, "min_players", g_MinPlayers);
		zpru_cfg_bool(j, "friendly_fire", g_FriendlyFire);
		zpru_cfg_int(j, "human_hp", g_HumanHp);
		zpru_cfg_int(j, "human_armor", g_HumanArmor);
		zpru_cfg_float(j, "fx.flash_alpha", g_FlashAlpha);
		zpru_cfg_list(j, "weapons_pool", g_Weapons);
		zpru_cfg_list(j, "start_sounds", g_Sounds);
		json_free(j);
	}
	if (!ArraySize(g_Weapons)) {
		ArrayPushString(g_Weapons, "ak47");
		ArrayPushString(g_Weapons, "m4a1");
	}
	zpru_mode_precache_sounds(g_Sounds);
	g_ModeId = zp_gamemodes_register(g_ZpName);
}

public plugin_init()
{
	register_concmd("zpru_test_mode_ffa", "cmd_test", ADMIN_RCON, "Запуск FFA");
	register_clcmd("zpru_ffa", "cmd_test");
}

public zp_fw_gamemodes_choose_pre(game_mode_id, skipchecks)
{
	if (game_mode_id != g_ModeId) return PLUGIN_CONTINUE;
	return zpru_mode_roll(g_Chance, g_MinPlayers, skipchecks);
}

public zp_fw_gamemodes_start(game_mode_id)
{
	if (game_mode_id != g_ModeId) return;
	
	g_EndingRound = false; /* Сброс при старте нового раунда */
	
	if (g_pFFAActive) set_pcvar_num(g_pFFAActive, 1);
	zp_gamemodes_set_allow_infect(false);
	if (cvar_deathmatch) set_pcvar_num(cvar_deathmatch, 0);
	set_cvar_num("mp_friendlyfire", 1);
	
	for (new id = 1; id <= g_MaxPlayers; id++)
	{
		if (is_user_alive(id))
		{
			zp_core_force_cure(id);
			zp_core_respawn_as_zombie(id, false);
			cs_set_player_team(id, CS_TEAM_CT);
			set_user_health(id, g_HumanHp);
			cs_set_user_armor(id, g_HumanArmor, CS_ARMOR_VESTHELM);
		}
	}

	set_task(0.5, "task_arm_all");
	set_task(1.0, "task_status", TASK_STATUS, _, _, "b");

	if (ArraySize(g_Sounds)) zpru_mode_play_sound(g_Sounds);
	zpru_screen_flash(0, g_FxColor[0], g_FxColor[1], g_FxColor[2], floatround(g_FlashAlpha));
	client_print(0, print_center, "FFA РЕЖИМ!^nКаждый сам за себя.");
}

public zp_fw_gamemodes_end(game_mode_id)
{
	if (game_mode_id != g_ModeId) return;
	if (g_pFFAActive) set_pcvar_num(g_pFFAActive, 0);
	set_cvar_num("mp_friendlyfire", 0); 
	if (cvar_deathmatch) set_pcvar_num(cvar_deathmatch, 2);
	remove_task(TASK_STATUS);
}

public zp_fw_core_spawn_post(id)
{
	if (g_pFFAActive && get_pcvar_num(g_pFFAActive) && is_user_alive(id))
	{
		zp_core_force_cure(id);
		cs_set_player_team(id, CS_TEAM_CT);
		set_user_health(id, g_HumanHp);
		set_task(0.5, "task_arm_single", id);
	}
}

public task_arm_single(id) { if (is_user_alive(id)) apply_gear(id); }
public task_arm_all() { for (new id = 1; id <= g_MaxPlayers; id++) if (is_user_alive(id)) apply_gear(id); }

apply_gear(id)
{
	strip_user_weapons(id);
	give_item(id, "weapon_knife");
	if (ArraySize(g_Weapons) == 0) return;

	new wname[32], wgive[32], wid, ent;
	ArrayGetString(g_Weapons, random_num(0, ArraySize(g_Weapons) - 1), wname, charsmax(wname));
	trim(wname);
	if (containi(wname, "weapon_") == 0) formatex(wgive, charsmax(wgive), "%s", wname);
	else formatex(wgive, charsmax(wgive), "weapon_%s", wname);

	wid = get_weaponid(wgive);
	if (wid <= 0) return;

	ent = fm_give_item(id, wgive);
	if (ent > 0) cs_set_weapon_ammo(ent, 30);
	cs_set_user_bpammo(id, wid, 255);
	engclient_cmd(id, wgive);

	give_item(id, "weapon_usp");
	cs_set_user_bpammo(id, CSW_USP, 100);
	give_item(id, "weapon_hegrenade");
	give_item(id, "weapon_flashbang");
	give_item(id, "weapon_smokegrenade");
}

public task_status()
{
	if (!g_pFFAActive || !get_pcvar_num(g_pFFAActive)) return;
	
	new alive_count = 0;
	new last_alive = 0;
	
	for (new id = 1; id <= g_MaxPlayers; id++) {
		if (is_user_alive(id)) {
			alive_count++;
			last_alive = id;
		}
	}
	
	set_hudmessage(g_FxColor[0], g_FxColor[1], g_FxColor[2], -1.0, 0.05, 0, 0.0, 1.0, 1.2, 0.0, -1);
	show_hudmessage(0, "FFA | Живых: %d", alive_count);

	// Если остался 1 или 0 живых и защита не активна
	if (alive_count <= 1 && last_alive > 0 && !g_EndingRound)
	{
		g_EndingRound = true;
		server_print("[ZPRU] FFA: Last alive = %d. Ending round in 2s.", last_alive);
		set_task(2.0, "task_force_end");
	}
}

public task_force_end()
{
	if (get_pcvar_num(g_pFFAActive))
	{
		server_print("[ZPRU] FFA: endround");
		server_cmd("endround");
	}
}