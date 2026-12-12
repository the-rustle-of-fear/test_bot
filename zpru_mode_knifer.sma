/*
 * ZPRU Knifer v3.4
 * 1 knifer (human, CT) vs horde of zombies (T).
 *
 * v3.4 fixes:
 *   - #include <cs_teams_api> — cs_set_player_team теперь определён (3 ошибки)
 *   - Float: cast на rational-literals — убраны warning 213
 *   - логика как в v3.3 (user_slap + damage>=30 = stab + watchdog)
 */
#include <amxmodx>
#include <amxmisc>
#include <fun>
#include <cstrike>
#include <fakemeta>
#include <hamsandwich>
#include <cs_ham_bots_api>
#include <cs_maxspeed_api>
#include <cs_player_models_api>
#include <cs_weap_models_api>
#include <cs_teams_api>
#include <zp50_core>
#include <zp50_gamemodes>
#include <zpru>
#include <zpru_mode>

#define PLUGIN_ID      "mode_knifer"
#define BUILD_MARKER   "v3.4-teamsfix"

#define flag_get(%1,%2)     (%1 & (1 << (%2 & 31)))
#define flag_set(%1,%2)     %1 |= (1 << (%2 & 31))
#define flag_unset(%1,%2)   %1 &= ~(1 << (%2 & 31))

#define TASK_AURA       1600
#define TASK_REGEN      1800
#define TASK_STRIP      2100
#define TASK_REAPPLY    7800
#define TASK_CHECKROUND 7900
#define TASK_VERIFY_END 7910

new g_ModeId = ZP_INVALID_GAME_MODE;
new g_IsKnifer;
new g_MaxPlayers;
new g_Target = 0;
new g_Sprite;
new bool:g_InHook = false;
new bool:g_CfgOk;
new bool:g_PrevAllowInfect = true;
new bool:g_Ending = false;

new g_Health, g_HealthPerPlayer;
new Float:g_Speed, Float:g_Gravity;
new bool:g_OneHit;
new g_StabDamage, g_SlashDamage;
new Float:g_SlashKnockback;
new g_RegenAmount;
new Float:g_RegenInterval;
new Float:g_SlashSpeed, Float:g_StabSpeed;
new bool:g_WeaponLock;
new g_ViewModel[64];
new g_WeaponModel[64];
new bool:g_Glow, g_GlowAmount;
new bool:g_Aura, g_AuraRadius;
new bool:g_Lightning, g_HitSparks;
new g_FxColor[3];
new g_SpriteName[64];
new g_Chance, g_MinPlayers;
new Array:g_Models, g_Sounds;
new g_RegenCap[33];

public plugin_precache()
{
    register_plugin("ZPRU Knifer", ZPRU_VERSION_STR, "ZPRU");
    log_amx("[KNF3] ===== BUILD %s PRECACHE =====", BUILD_MARKER);

    g_MaxPlayers = get_maxplayers();
    g_Models = ArrayCreate(32);
    g_Sounds = ArrayCreate(64);
    zpru_ui_color(ZPRU_COLOR_NEUTRAL, g_FxColor[0], g_FxColor[1], g_FxColor[2]);

    load_config();

    if (g_SpriteName[0] && file_exists(g_SpriteName))
        g_Sprite = precache_model(g_SpriteName);
    if (g_ViewModel[0] && file_exists(g_ViewModel))
        precache_model(g_ViewModel);
    else g_ViewModel[0] = 0;
    if (g_WeaponModel[0] && file_exists(g_WeaponModel))
        precache_model(g_WeaponModel);
    else g_WeaponModel[0] = 0;

    zpru_mode_precache_models(g_Models);
    zpru_mode_precache_sounds(g_Sounds);

    RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage");
    RegisterHam(Ham_Killed, "player", "fw_Killed", 1);

    if (LibraryExists("cs_ham_bots_api", LibType_Library))
    {
        RegisterHamBots(Ham_TakeDamage, "fw_TakeDamage");
        RegisterHamBots(Ham_Killed, "fw_Killed", 1);
    }

    g_ModeId = zp_gamemodes_register("Knifer Mode");
    log_amx("[KNF3] PRECACHE DONE mode_id=%d", g_ModeId);
}

load_config()
{
    g_Health = 0; g_HealthPerPlayer = 1000;
    g_Speed = 0.95;
    g_Gravity = 0.75;
    g_OneHit = false;
    g_StabDamage = 1000; g_SlashDamage = 5;
    g_SlashKnockback = 9800.0;
    g_RegenAmount = 2; g_RegenInterval = 1.0;
    g_SlashSpeed = 2.78; g_StabSpeed = 1.0;
    g_WeaponLock = true;
    g_ViewModel[0] = 0;
    g_WeaponModel[0] = 0;
    g_Glow = true; g_GlowAmount = 15;
    g_Aura = true; g_AuraRadius = 20;
    g_Lightning = true; g_HitSparks = true;
    copy(g_SpriteName, charsmax(g_SpriteName), "sprites/ledglow.spr");
    g_Chance = 20; g_MinPlayers = 0;

    ArrayPushString(g_Models, "leet");
    ArrayPushString(g_Models, "sas");

    new JSON:j = zpru_cfg_load(PLUGIN_ID);
    if (j == Invalid_JSON || !json_is_object(j))
    {
        if (j != Invalid_JSON) json_free(j);
        log_amx("[KNF3] JSON not found, using defaults");
        return;
    }
    g_CfgOk = true;

    zpru_cfg_int(j, "chance", g_Chance);
    zpru_cfg_int(j, "min_players", g_MinPlayers);
    zpru_cfg_int(j, "knifer.health", g_Health);
    zpru_cfg_int(j, "knifer.health_per_player", g_HealthPerPlayer);
    zpru_cfg_float(j, "knifer.speed", g_Speed);
    zpru_cfg_float(j, "knifer.gravity", g_Gravity);
    zpru_cfg_bool(j, "knifer.one_hit", g_OneHit);
    zpru_cfg_int(j, "knifer.stab_damage", g_StabDamage);
    zpru_cfg_int(j, "knifer.slash_damage", g_SlashDamage);
    zpru_cfg_float(j, "knifer.slash_knockback", g_SlashKnockback);
    zpru_cfg_int(j, "knifer.regen_amount", g_RegenAmount);
    zpru_cfg_float(j, "knifer.regen_interval", g_RegenInterval);
    zpru_cfg_float(j, "knifer.slash_speed", g_SlashSpeed);
    zpru_cfg_float(j, "knifer.stab_speed", g_StabSpeed);
    zpru_cfg_bool(j, "knifer.weapon_lock", g_WeaponLock);
    zpru_cfg_str(j, "knifer.view_model", g_ViewModel, charsmax(g_ViewModel));
    zpru_cfg_str(j, "knifer.weapon_model", g_WeaponModel, charsmax(g_WeaponModel));

    ArrayClear(g_Models);
    if (json_object_has_value(j, "knifer.models", JSONArray))
    {
        new JSON:arr = json_object_get_value(j, "knifer.models");
        new n = json_array_get_count(arr), m[32];
        for (new i = 0; i < n; i++)
        {
            m[0] = 0;
            json_array_get_string(arr, i, m, charsmax(m));
            if (m[0]) ArrayPushString(g_Models, m);
        }
        json_free(arr);
    }
    if (!ArraySize(g_Models))
    {
        ArrayPushString(g_Models, "leet");
        ArrayPushString(g_Models, "sas");
    }

    zpru_cfg_bool(j, "fx.glow", g_Glow);
    zpru_cfg_int(j, "fx.glow_amount", g_GlowAmount);
    zpru_cfg_bool(j, "fx.aura", g_Aura);
    zpru_cfg_int(j, "fx.aura_radius", g_AuraRadius);
    zpru_cfg_bool(j, "fx.lightning", g_Lightning);
    zpru_cfg_bool(j, "fx.hit_sparks", g_HitSparks);
    zpru_cfg_str(j, "fx.sprite", g_SpriteName, charsmax(g_SpriteName));
    new cname[16];
    zpru_cfg_str(j, "fx.color", cname, charsmax(cname));
    zpru_color_by_name(cname, g_FxColor[0], g_FxColor[1], g_FxColor[2]);

    json_free(j);
    log_amx("[KNF3] JSON loaded OK");
}

public plugin_init()
{
    log_amx("[KNF3] ===== INIT =====");

    RegisterHam(Ham_Touch, "weaponbox", "fw_TouchWeapon");
    RegisterHam(Ham_Touch, "armoury_entity", "fw_TouchWeapon");
    RegisterHam(Ham_Touch, "weapon_shield", "fw_TouchWeapon");

    register_concmd("zpru_knifer_start",     "cmd_start",     ADMIN_RCON, "[nick]");
    register_clcmd ("zpru_knifer_start",     "cmd_start",     ADMIN_RCON, "[nick]");
    register_concmd("zpru_knifer_stop",      "cmd_stop",      ADMIN_RCON, "");
    register_clcmd ("zpru_knifer_stop",      "cmd_stop",      ADMIN_RCON, "");
    register_concmd("zpru_knifer_status",    "cmd_status",    ADMIN_RCON, "");
    register_clcmd ("zpru_knifer_status",    "cmd_status",    ADMIN_RCON, "");
    register_concmd("zpru_knifer_forceflag", "cmd_forceflag", ADMIN_RCON, "<nick>");
    register_clcmd ("zpru_knifer_forceflag", "cmd_forceflag", ADMIN_RCON, "<nick>");

    zpru_register_test_cmd(PLUGIN_ID, "cmd_test_knifer");

    log_amx("[KNF3] ===== INIT DONE =====");
}

public zp_fw_gamemodes_choose_pre(game_mode_id, skipchecks)
{
    if (game_mode_id != g_ModeId) return PLUGIN_CONTINUE;
    log_amx("[KNF3] choose_pre skip=%d", skipchecks);
    if (skipchecks) return PLUGIN_CONTINUE;
    if (g_Chance <= 0) return PLUGIN_HANDLED;
    if (count_alive() < g_MinPlayers) return PLUGIN_HANDLED;
    if (random_num(1, g_Chance) != 1) return PLUGIN_HANDLED;
    return PLUGIN_CONTINUE;
}

public zp_fw_gamemodes_choose_post(game_mode_id, target_player)
{
    if (game_mode_id != g_ModeId) return;
    if (target_player >= 1 && target_player <= g_MaxPlayers && is_user_alive(target_player))
        g_Target = target_player;
    else
        g_Target = random_alive();
    log_amx("[KNF3] choose_post raw=%d -> %d", target_player, g_Target);
}

public zp_fw_gamemodes_start(game_mode_id)
{
    if (game_mode_id != g_ModeId) return;
    log_amx("[KNF3] gamemode START target=%d", g_Target);

    if (g_Target < 1 || g_Target > g_MaxPlayers || !is_user_alive(g_Target))
        g_Target = random_alive();
    if (g_Target < 1) { log_amx("[KNF3] no target"); return; }

    g_PrevAllowInfect = bool:zp_gamemodes_get_allow_infect();
    zp_gamemodes_set_allow_infect(false);
    log_amx("[KNF3] allow_infect was %d, set to 0", g_PrevAllowInfect);

    zp_core_force_cure(g_Target);
    cs_set_player_team(g_Target, CsTeams:CS_TEAM_CT);
    log_amx("[KNF3] knifer -> human + team CT");

    for (new i = 1; i <= g_MaxPlayers; i++)
    {
        if (!is_user_alive(i) || i == g_Target) continue;
        if (!zp_core_is_zombie(i)) zp_core_force_infect(i);
    }

    log_amx("[KNF3] knifer id=%d is_zombie=%d team=%d",
        g_Target, zp_core_is_zombie(g_Target), get_user_team(g_Target));

    flag_set(g_IsKnifer, g_Target);
    apply_knifer(g_Target);

    new nm[32]; get_user_name(g_Target, nm, 31);
    client_print(0, print_chat, "[KNIFER] %s is the KNIFER!", nm);
    log_amx("[KNF3] START done id=%d name=%s", g_Target, nm);

    g_Ending = false;
    remove_task(TASK_CHECKROUND);
    set_task(1.0, "task_check_round", TASK_CHECKROUND, _, _, "b");
}

public zp_fw_gamemodes_end(game_mode_id)
{
    if (game_mode_id != g_ModeId) return;
    log_amx("[KNF3] gamemode END");
    remove_task(TASK_CHECKROUND);
    g_Ending = false;
    zp_gamemodes_set_allow_infect(g_PrevAllowInfect);
    for (new i = 1; i <= g_MaxPlayers; i++) clear_knifer(i);
}

public zp_fw_core_spawn_post(id)
{
    if (flag_get(g_IsKnifer, id))
        set_task(0.1, "task_reapply", id + TASK_REAPPLY);
}

public task_reapply(taskid)
{
    new id = taskid - TASK_REAPPLY;
    if (flag_get(g_IsKnifer, id) && is_user_alive(id))
        apply_knifer(id);
}

public zp_fw_core_infect(id, attacker)
{
    if (flag_get(g_IsKnifer, id))
    {
        log_amx("[KNF3] WARNING: knifer id=%d got infected by %d! Clearing flag.", id, attacker);
        clear_knifer(id);
    }
}

public task_check_round()
{
    if (g_Ending) return;
    if (g_ModeId != zp_gamemodes_get_current()) return;

    new humans = 0, zombies = 0, alive_total = 0;
    new knifer_alive = 0;

    for (new i = 1; i <= g_MaxPlayers; i++)
    {
        if (!is_user_alive(i)) continue;
        alive_total++;
        if (flag_get(g_IsKnifer, i))
        {
            humans++;
            knifer_alive = 1;
        }
        else if (zp_core_is_zombie(i))
            zombies++;
        else
            humans++;
    }

    server_print("[KNF3] check: knifer_alive=%d humans=%d zombies=%d alive=%d",
        knifer_alive, humans, zombies, alive_total);

    new bool:should_end = false;
    if (!knifer_alive) should_end = true;
    else if (zombies == 0) should_end = true;
    else if (alive_total <= 1) should_end = true;

    if (should_end)
    {
        g_Ending = true;
        remove_task(TASK_CHECKROUND);
        set_task(1.0, "task_force_end");
    }
}

public task_force_end()
{
    server_print("[KNF3] endround");
    server_cmd("endround");
    set_task(1.5, "task_verify_end");
}

public task_verify_end()
{
    if (zp_gamemodes_get_current() == g_ModeId)
    {
        server_print("[KNF3] endround FAILED -> sv_restart 1");
        server_cmd("sv_restart 1");
    }
}

apply_knifer(id)
{
    if (!is_user_alive(id) || !flag_get(g_IsKnifer, id)) return;

    cs_set_player_team(id, CsTeams:CS_TEAM_CT);

    new hp = (g_Health > 0) ? g_Health : g_HealthPerPlayer * count_alive();
    if (hp < 100) hp = 100;
    set_user_health(id, hp);
    set_user_gravity(id, g_Gravity);
    cs_set_player_maxspeed(id, g_Speed, true);

    if (ArraySize(g_Models) > 0)
    {
        new model[32];
        ArrayGetString(g_Models, random_num(0, ArraySize(g_Models)-1), model, charsmax(model));
        cs_set_player_model(id, model);
    }

    strip_all(id);
    give_item(id, "weapon_knife");
    engclient_cmd(id, "weapon_knife");

    if (g_ViewModel[0])
        cs_set_player_view_model(id, CSW_KNIFE, g_ViewModel);
    if (g_WeaponModel[0])
        cs_set_player_weap_model(id, CSW_KNIFE, g_WeaponModel);

    if (g_Glow)
        set_user_rendering(id, kRenderFxGlowShell, g_FxColor[0], g_FxColor[1], g_FxColor[2], kRenderNormal, g_GlowAmount);

    remove_task(id + TASK_AURA);
    if (g_Aura) set_task(0.2, "task_aura", id + TASK_AURA, _, _, "b");

    g_RegenCap[id] = hp;
    remove_task(id + TASK_REGEN);
    if (g_RegenAmount > 0) set_task(g_RegenInterval, "task_regen", id + TASK_REGEN, _, _, "b");

    remove_task(id + TASK_STRIP);
    set_task(0.3, "task_strip", id + TASK_STRIP, _, _, "b");

    log_amx("[KNF3] apply id=%d hp=%d team=%d zombie=%d",
        id, hp, get_user_team(id), zp_core_is_zombie(id));
}

clear_knifer(id)
{
    remove_task(id + TASK_AURA);
    remove_task(id + TASK_REGEN);
    remove_task(id + TASK_STRIP);
    remove_task(id + TASK_REAPPLY);
    if (g_Glow && is_user_connected(id)) set_user_rendering(id);
    if (is_user_connected(id))
    {
        cs_reset_player_view_model(id, CSW_KNIFE);
        cs_reset_player_weap_model(id, CSW_KNIFE);
    }
    flag_unset(g_IsKnifer, id);
}

public task_aura(taskid)
{
    new id = taskid - TASK_AURA;
    if (!is_user_alive(id) || !flag_get(g_IsKnifer, id)) { remove_task(taskid); return; }
    new origin[3]; get_user_origin(id, origin);
    zpru_fx_aura(origin, g_FxColor[0], g_FxColor[1], g_FxColor[2], g_AuraRadius);
}

public task_regen(taskid)
{
    new id = taskid - TASK_REGEN;
    if (!is_user_alive(id) || !flag_get(g_IsKnifer, id)) { remove_task(taskid); return; }
    new hp = get_user_health(id);
    if (hp >= g_RegenCap[id]) return;
    new newhp = hp + g_RegenAmount;
    if (newhp > g_RegenCap[id]) newhp = g_RegenCap[id];
    set_user_health(id, newhp);
}

public task_strip(taskid)
{
    new id = taskid - TASK_STRIP;
    if (!is_user_alive(id) || !flag_get(g_IsKnifer, id)) { remove_task(taskid); return; }

    strip_all(id);

    if (get_user_weapon(id) != CSW_KNIFE)
    {
        if (!user_has_weapon(id, CSW_KNIFE))
            give_item(id, "weapon_knife");
        engclient_cmd(id, "weapon_knife");
        engclient_cmd(id, "use", "weapon_knife");
        log_amx("[KNF3] task_strip -> re-selected knife id=%d", id);
    }
}

public fw_TakeDamage(victim, inflictor, attacker, Float:damage, damage_type)
{
    if (g_InHook) return HAM_IGNORED;
    if (attacker < 1 || attacker > g_MaxPlayers) return HAM_IGNORED;
    if (victim < 1 || victim > g_MaxPlayers) return HAM_IGNORED;
    if (victim == attacker) return HAM_IGNORED;
    if (!is_user_alive(attacker) || !is_user_alive(victim)) return HAM_IGNORED;

    if (!flag_get(g_IsKnifer, attacker)) return HAM_IGNORED;
    if (get_user_weapon(attacker) != CSW_KNIFE) return HAM_IGNORED;

    log_amx("[KNF3] HIT vic=%d vanilla=%.1f", victim, damage);

    if (g_HitSparks)
    {
        new origin[3]; get_user_origin(victim, origin);
        zpru_fx_sparks(origin);
    }

    /* Отменяем vanilla-урон — применим свой */
    SetHamParamFloat(4, 0.0);

    new hp_before = get_user_health(victim);
    new dealt = 0;
    new bool:killed = false;

    if (damage >= 30.0)
    {
        /* STAB */
        if (g_OneHit)
        {
            user_kill(victim, 1);
            dealt = hp_before;
            killed = true;
            log_amx("[KNF3] STAB KILL %d", victim);
        }
        else
        {
            user_slap(victim, g_StabDamage, false);
            dealt = hp_before - get_user_health(victim);
            killed = (get_user_health(victim) <= 0);
            log_amx("[KNF3] STAB dmg=%d dealt=%d (user_slap)", g_StabDamage, dealt);
        }
    }
    else
    {
        /* SLASH */
        user_slap(victim, g_SlashDamage, false);
        dealt = hp_before - get_user_health(victim);
        killed = (get_user_health(victim) <= 0);
        log_amx("[KNF3] SLASH dmg=%d dealt=%d kb=%.0f", g_SlashDamage, dealt, g_SlashKnockback);

        if (g_SlashKnockback > 0.0 && is_user_alive(victim))
        {
            new Float:vic[3], Float:att[3], Float:dist, Float:vel[3];
            pev(victim, pev_origin, vic);
            pev(attacker, pev_origin, att);
            dist = get_distance_f(vic, att);
            if (dist > 1.0)
            {
                vel[0] = (vic[0] - att[0]) / dist * g_SlashKnockback;
                vel[1] = (vic[1] - att[1]) / dist * g_SlashKnockback;
                vel[2] = 250.0;
                set_pev(victim, pev_velocity, vel);
            }
        }
    }

    /* Показываем урон в HUD (dmghud не видит из-за HAM_SUPERCEDE) */
    if (is_user_connected(attacker) && dealt > 0)
    {
        zpru_hud_set(ZPRU_ZONE_CROSSHAIR, ZPRU_COLOR_REWARD, 1.5, 0);
        if (killed || !is_user_alive(victim))
            show_hudmessage(attacker, "-%d | KILL", dealt);
        else
            show_hudmessage(attacker, "-%d HP | Осталось: %d", dealt, get_user_health(victim));
    }

    return HAM_SUPERCEDE;
}
public fw_Killed(victim, attacker, shouldgib)
{
    if (flag_get(g_IsKnifer, victim)) remove_task(victim + TASK_AURA);
    if (g_Lightning && attacker >= 1 && attacker <= g_MaxPlayers
        && flag_get(g_IsKnifer, attacker) && victim != attacker)
    {
        new origin[3]; get_user_origin(victim, origin);
        origin[2] -= 26;
        zpru_fx_lightning(origin, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
    }
}

public fw_TouchWeapon(ent, id)
{
    if (id < 1 || id > g_MaxPlayers) return HAM_IGNORED;
    if (!is_user_alive(id)) return HAM_IGNORED;
    if (!g_WeaponLock) return HAM_IGNORED;
    if (!flag_get(g_IsKnifer, id)) return HAM_IGNORED;
    log_amx("[KNF3] blocked pickup id=%d", id);
    return HAM_SUPERCEDE;
}

strip_all(id)
{
    new weapons[32], num, wname[32], wEnt;
    get_user_weapons(id, weapons, num);
    for (new i = 0; i < num; i++)
    {
        if (weapons[i] == CSW_KNIFE || weapons[i] == 0) continue;
        get_weaponname(weapons[i], wname, charsmax(wname));
        wEnt = 0;
        while ((wEnt = engfunc(EngFunc_FindEntityByString, wEnt, "classname", wname)) && pev(wEnt, pev_owner) != id) {}
        if (!wEnt) continue;
        ExecuteHamB(Ham_RemovePlayerItem, id, wEnt);
        ExecuteHamB(Ham_Item_Kill, wEnt);
        set_pev(id, pev_weapons, pev(id, pev_weapons) & ~(1 << weapons[i]));
        log_amx("[KNF3] strip id=%d removed %s", id, wname);
    }
}

count_alive()
{
    new n = 0;
    for (new i = 1; i <= g_MaxPlayers; i++) if (is_user_alive(i)) n++;
    return n;
}

random_alive()
{
    new alive[33], count = 0;
    for (new i = 1; i <= g_MaxPlayers; i++) if (is_user_alive(i)) alive[count++] = i;
    if (count < 1) return 0;
    return alive[random_num(0, count - 1)];
}

public cmd_start(id, level, cid)
{
    log_amx("[KNF3] cmd_start CALLED id=%d level=%d cid=%d", id, level, cid);

    if (!cmd_access(id, level, cid, 1))
    {
        log_amx("[KNF3] cmd_start ACCESS DENIED");
        return PLUGIN_HANDLED;
    }

    new arg[32]; read_argv(1, arg, 31);
    new target = id;

    if (arg[0])
    {
        target = cmd_target(id, arg, CMDTARGET_ALLOW_SELF);
        log_amx("[KNF3] cmd_start target='%s' -> %d", arg, target);
        if (!target) { console_print(id, "[KNIFER] not found: %s", arg); return PLUGIN_HANDLED; }
    }

    if (!is_user_alive(target))
    {
        console_print(id, "[KNIFER] target dead");
        return PLUGIN_HANDLED;
    }

    g_Target = target;
    log_amx("[KNF3] cmd_start mode_id=%d target=%d", g_ModeId, target);

    if (zp_gamemodes_start(g_ModeId, target))
    {
        console_print(id, "[KNIFER] started via ZP mode");
        return PLUGIN_HANDLED;
    }

    log_amx("[KNF3] cmd_start ZP failed -> manual");
    console_print(id, "[KNIFER] ZP rejected (mid-round) - manual start");

    g_PrevAllowInfect = bool:zp_gamemodes_get_allow_infect();
    zp_gamemodes_set_allow_infect(false);

    zp_core_force_cure(target);
    cs_set_player_team(target, CsTeams:CS_TEAM_CT);
    for (new i = 1; i <= g_MaxPlayers; i++)
    {
        if (!is_user_alive(i) || i == target) continue;
        if (!zp_core_is_zombie(i)) zp_core_force_infect(i);
    }
    flag_set(g_IsKnifer, target);
    apply_knifer(target);

    g_Ending = false;
    remove_task(TASK_CHECKROUND);
    set_task(1.0, "task_check_round", TASK_CHECKROUND, _, _, "b");

    console_print(id, "[KNIFER] manual start OK id=%d", target);
    return PLUGIN_HANDLED;
}

public cmd_stop(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED;
    remove_task(TASK_CHECKROUND);
    g_Ending = false;
    for (new i = 1; i <= g_MaxPlayers; i++) clear_knifer(i);
    console_print(id, "[KNIFER] cleared");
    return PLUGIN_HANDLED;
}

public cmd_status(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED;
    new n = 0;
    for (new i = 1; i <= g_MaxPlayers; i++)
        if (flag_get(g_IsKnifer, i)) { n++; console_print(id, "  id=%d knifer zombie=%d team=%d", i, zp_core_is_zombie(i), get_user_team(i)); }
    console_print(id, "[KNIFER] build=%s mode=%d cfg=%d knifers=%d ending=%d",
        BUILD_MARKER, g_ModeId, g_CfgOk, n, g_Ending);
    return PLUGIN_HANDLED;
}

public cmd_forceflag(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED;
    new arg[32]; read_argv(1, arg, 31);
    if (!arg[0]) { console_print(id, "usage: zpru_knifer_forceflag <nick>"); return PLUGIN_HANDLED; }
    new target = cmd_target(id, arg, CMDTARGET_ALLOW_SELF);
    if (!target) { console_print(id, "[KNIFER] not found"); return PLUGIN_HANDLED; }
    flag_set(g_IsKnifer, target);
    apply_knifer(target);
    new nm[32]; get_user_name(target, nm, 31);
    console_print(id, "[KNIFER] forceflag: %s (id=%d)", nm, target);
    return PLUGIN_HANDLED;
}

public cmd_test_knifer(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED;
    new n = 0;
    for (new i = 1; i <= g_MaxPlayers; i++) if (flag_get(g_IsKnifer, i)) n++;
    console_print(id, "[KNIFER] build=%s mode=%d cfg=%d knifers=%d ending=%d",
        BUILD_MARKER, g_ModeId, g_CfgOk, n, g_Ending);
    return PLUGIN_HANDLED;
}

public client_disconnected(id)
{
    clear_knifer(id);
}