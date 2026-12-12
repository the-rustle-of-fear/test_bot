/*
 * ZPRU Game Mode: Dragon v1.2
 * v1.2: all logic in client_PreThink (engine):
 *         - energy uses its own g_LastThink tracker (fw_PreThink conflicts removed)
 *         - button detection via get_user_button + g_LastButton (FM_CmdStart removed)
 *         - freeze: get_user_aiming + TraceLine fallback
 *         - diagnostic log_amx at every step
 * Config : configs/zpru_custom/mode_dragon.json
 * Lang   : data/lang/zpru_custom/zpru_mode_dragon.txt
 * Test   : zpru_test_mode_dragon  (status) | zpru_test_mode_dragon start
 */
#include <amxmodx>
#include <amxmisc>
#include <fun>
#include <cstrike>
#include <fakemeta>
#include <engine>
#include <hamsandwich>
#include <cs_ham_bots_api>
#include <cs_maxspeed_api>
#include <cs_player_models_api>
#include <cs_weap_models_api>
#include <cs_teams_api>
#include <zp50_core>
#include <zp50_gamemodes>
#include <zp50_deathmatch>
#include <zpru_mode>
#include <zpru_move>

native zp_grenade_frost_set(id, set);

#define PLUGIN_ID	"mode_dragon"
#define TASK_AURA	1200
#define TASK_APPLY	1300
#define TASK_STATUS	1400
#define TASK_THAW	1500

#define flag_get(%1,%2)		(%1 & (1 << (%2 & 31)))
#define flag_set(%1,%2)		%1 |= (1 << (%2 & 31))
#define flag_unset(%1,%2)	%1 &= ~(1 << (%2 & 31))

const Float:AURA_INTERVAL = 0.2;
const Float:APPLY_DELAY = 0.1;
const Float:STATUS_INTERVAL = 0.5;
const Float:FLY_START_MIN = 0.5;

new g_ZpName[32] = "Dragon Mode";
new g_Chance = 20, g_MinPlayers = 0;
new bool:g_AllowRespawn = false, bool:g_ShowHud = true, bool:g_PlaySounds = true;
new g_Health = 0, g_HealthPerPlayer = 2000;
new Float:g_Speed = 1.05, Float:g_Gravity = 0.5, Float:g_DamageMult = 2.0;
new bool:g_KillExplode = true, bool:g_ImmuneFrost = true, bool:g_ImmuneFire = false;
new Float:g_FlySpeed = 300.0, Float:g_FlyTime = 8.0, Float:g_FlyRegen = 0.5;
new g_FreezeDist = 1000;
new Float:g_FreezeCooldown = 10.0, Float:g_FreezeTime = 5.0;
new g_FreezeSound[64] = "weapons/sg_explode.wav";
new g_ClawModel[64];
new bool:g_Glow = true, g_GlowAmount = 15;
new bool:g_Aura = true, g_AuraRadius = 20, bool:g_Trail = true;
new g_FlashAlpha = 60;
new g_FxColor[3], g_IceColor[3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new bool:g_CfgOk;
new Array:g_Models, Array:g_Sounds;
new g_ModeId = ZP_INVALID_GAME_MODE;
new g_Sprite;
new g_Target;
new g_IsDragon, g_Frozen, g_Flying;
new g_MaxPlayers;
new Float:g_Energy[33], Float:g_LastThink[33], Float:g_NextFreeze[33];
#define TASK_FREEZE_HOLD  1600
new Float:g_FrozenMaxspeed[33];
new g_LastButton[33];
new bool:g_PrevAllowInfect = true;

public plugin_precache()
{
    register_plugin("ZPRU Mode: Dragon", ZPRU_VERSION_STR, "ZPRU");
    zpru_register_lang(PLUGIN_ID);

    g_MaxPlayers = get_maxplayers();
    g_Models = ArrayCreate(32);
    g_Sounds = ArrayCreate(64);
    zpru_ui_color(ZPRU_COLOR_ZOMBIE, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
    zpru_ui_color(ZPRU_COLOR_HUMAN, g_IceColor[0], g_IceColor[1], g_IceColor[2]);

    load_config();

    if (g_SpriteName[0] && file_exists(g_SpriteName))
        g_Sprite = precache_model(g_SpriteName);
    if (g_ClawModel[0])
    {
        if (file_exists(g_ClawModel))
            precache_model(g_ClawModel);
        else
            g_ClawModel[0] = 0;
    }
    if (g_FreezeSound[0])
    {
        new path[80];
        formatex(path, charsmax(path), "sound/%s", g_FreezeSound);
        if (file_exists(path))
            precache_sound(g_FreezeSound);
        else
            g_FreezeSound[0] = 0;
    }
    zpru_mode_precache_models(g_Models);
    zpru_mode_precache_sounds(g_Sounds);

    g_ModeId = zp_gamemodes_register(g_ZpName);
}

public plugin_init()
{
    RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage");
    RegisterHamBots(Ham_TakeDamage, "fw_TakeDamage");
    RegisterHam(Ham_Killed, "player", "fw_Killed");
    RegisterHamBots(Ham_Killed, "fw_Killed");
	register_forward(FM_CmdStart, "fw_CmdStart");
    zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

load_config()
{
    new JSON:j = zpru_cfg_load(PLUGIN_ID);
    if (j == Invalid_JSON || !json_is_object(j))
    {
        if (j != Invalid_JSON) json_free(j);
        log_amx("%L", LANG_SERVER, "ZPRU_MODE_DRAGON_LOG_NOCONF", "mode_dragon.json");
        ArrayPushString(g_Models, "zombie_source");
        return;
    }
    g_CfgOk = true;

    zpru_cfg_str(j, "zp_name", g_ZpName, charsmax(g_ZpName));
    zpru_cfg_int(j, "chance", g_Chance);
    zpru_cfg_int(j, "min_players", g_MinPlayers);
    zpru_cfg_bool(j, "allow_respawn", g_AllowRespawn);
    zpru_cfg_bool(j, "show_hud", g_ShowHud);
    zpru_cfg_bool(j, "sounds", g_PlaySounds);
    zpru_cfg_list(j, "start_sounds", g_Sounds);

    zpru_cfg_int(j, "dragon.health", g_Health);
    zpru_cfg_int(j, "dragon.health_per_player", g_HealthPerPlayer);
    zpru_cfg_float(j, "dragon.speed", g_Speed);
    zpru_cfg_float(j, "dragon.gravity", g_Gravity);
    zpru_cfg_float(j, "dragon.damage_mult", g_DamageMult);
    zpru_cfg_bool(j, "dragon.kill_explode", g_KillExplode);
    zpru_cfg_bool(j, "dragon.immune_frost", g_ImmuneFrost);
    zpru_cfg_bool(j, "dragon.immune_fire", g_ImmuneFire);
    zpru_cfg_float(j, "dragon.fly_speed", g_FlySpeed);
    zpru_cfg_float(j, "dragon.fly_time", g_FlyTime);
    zpru_cfg_float(j, "dragon.fly_regen", g_FlyRegen);
    zpru_cfg_int(j, "dragon.freeze_distance", g_FreezeDist);
    zpru_cfg_float(j, "dragon.freeze_cooldown", g_FreezeCooldown);
    zpru_cfg_float(j, "dragon.freeze_time", g_FreezeTime);
    zpru_cfg_str(j, "dragon.freeze_sound", g_FreezeSound, charsmax(g_FreezeSound));
    zpru_cfg_str(j, "dragon.claw_model", g_ClawModel, charsmax(g_ClawModel));
    zpru_cfg_list(j, "dragon.models", g_Models);

    zpru_cfg_bool(j, "fx.glow", g_Glow);
    zpru_cfg_int(j, "fx.glow_amount", g_GlowAmount);
    zpru_cfg_bool(j, "fx.aura", g_Aura);
    zpru_cfg_int(j, "fx.aura_radius", g_AuraRadius);
    zpru_cfg_bool(j, "fx.trail", g_Trail);
    zpru_cfg_int(j, "fx.start_flash_alpha", g_FlashAlpha);
    zpru_cfg_str(j, "fx.sprite", g_SpriteName, charsmax(g_SpriteName));

    new cname[16];
    zpru_cfg_str(j, "fx.color", cname, charsmax(cname));
    zpru_color_by_name(cname, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
    cname[0] = 0;
    zpru_cfg_str(j, "fx.freeze_color", cname, charsmax(cname));
    zpru_color_by_name(cname, g_IceColor[0], g_IceColor[1], g_IceColor[2]);
    json_free(j);

    g_GlowAmount = clamp(g_GlowAmount, 0, zpru_ui_glow_max());
    g_AuraRadius = clamp(g_AuraRadius, 1, 255);
    g_FlashAlpha = clamp(g_FlashAlpha, 0, 255);
    g_FreezeDist = clamp(g_FreezeDist, 64, 8000);
    if (g_Speed <= 0.0) g_Speed = 1.0;
    if (g_FlyTime < 0.5) g_FlyTime = 0.5;
    if (!ArraySize(g_Models)) ArrayPushString(g_Models, "zombie_source");
}

/* ZP forwards */
public zp_fw_deathmatch_respawn_pre(id)
{
    if (zp_gamemodes_get_current() != g_ModeId) return PLUGIN_CONTINUE;
    return g_AllowRespawn ? PLUGIN_CONTINUE : PLUGIN_HANDLED;
}
public zp_fw_core_spawn_post(id)
{
    if (flag_get(g_IsDragon, id)) clear_dragon(id);
    if (flag_get(g_Frozen, id)) thaw(id);
    if (zp_gamemodes_get_current() == g_ModeId)
        zp_core_respawn_as_zombie(id, false);
}
public zp_fw_gamemodes_choose_pre(game_mode_id, skipchecks)
{
    if (game_mode_id != g_ModeId) return PLUGIN_CONTINUE;
    return zpru_mode_roll(g_Chance, g_MinPlayers, skipchecks);
}
public zp_fw_gamemodes_choose_post(game_mode_id, target_player)
{
    if (game_mode_id != g_ModeId) return;
    g_Target = (target_player == RANDOM_TARGET_PLAYER) ? zpru_random_alive() : target_player;
}
public zp_fw_gamemodes_start(game_mode_id)
{
    if (game_mode_id != g_ModeId || !is_user_alive(g_Target)) return;
    g_PrevAllowInfect = bool:zp_gamemodes_get_allow_infect();
    zp_gamemodes_set_allow_infect(false);
    flag_set(g_IsDragon, g_Target);
    zp_core_force_infect(g_Target);
    set_task(APPLY_DELAY, "task_apply", g_Target + TASK_APPLY);
    new id;
    for (id = 1; id <= g_MaxPlayers; id++)
        if (is_user_alive(id) && !flag_get(g_IsDragon, id))
            cs_set_player_team(id, CS_TEAM_CT);
    start_effects();
}
public zp_fw_gamemodes_end(game_mode_id)
{
    if (game_mode_id != g_ModeId) return;
    zp_gamemodes_set_allow_infect(g_PrevAllowInfect);
    new id;
    for (id = 1; id <= g_MaxPlayers; id++)
    {
        if (flag_get(g_IsDragon, id)) clear_dragon(id);
        if (flag_get(g_Frozen, id)) thaw(id);
    }
}
public zp_fw_core_infect_post(id, attacker)
{
    if (flag_get(g_IsDragon, id)) apply_dragon(id);
}
public zp_fw_core_cure(id, attacker)
{
    if (flag_get(g_IsDragon, id)) clear_dragon(id);
}
public zp_fw_grenade_frost_pre(id)
{
    if (g_ImmuneFrost && flag_get(g_IsDragon, id)) return PLUGIN_HANDLED;
    return PLUGIN_CONTINUE;
}
public zp_fw_grenade_fire_pre(id)
{
    if (g_ImmuneFire && flag_get(g_IsDragon, id)) return PLUGIN_HANDLED;
    return PLUGIN_CONTINUE;
}
public client_disconnected(id)
{
    if (flag_get(g_IsDragon, id)) clear_dragon(id);
    if (flag_get(g_Frozen, id)) thaw(id);
}

/* dragon kit */
public task_apply(taskid) { apply_dragon(taskid - TASK_APPLY); }


/* frozen humans can't shoot / attack */
public fw_CmdStart(id, uc_handle, seed)
{
    if (id < 1 || id > g_MaxPlayers) return FMRES_IGNORED;
    if (!flag_get(g_Frozen, id)) return FMRES_IGNORED;

    new button = get_uc(uc_handle, UC_Buttons);
    if (button & (IN_ATTACK | IN_ATTACK2))
        set_uc(uc_handle, UC_Buttons, button & ~(IN_ATTACK | IN_ATTACK2));
    return FMRES_IGNORED;
}

apply_dragon(id)
{
    if (!is_user_alive(id) || !flag_get(g_IsDragon, id)) return;

    new hp = (g_Health > 0) ? g_Health : g_HealthPerPlayer * zpru_alive_count();
    set_user_health(id, hp);
    set_user_gravity(id, g_Gravity);
    cs_set_player_maxspeed(id, g_Speed, true);

    new model[32];
    ArrayGetString(g_Models, random_num(0, ArraySize(g_Models) - 1), model, charsmax(model));
    cs_set_player_model(id, model);
    if (g_ClawModel[0])
        cs_set_player_view_model(id, CSW_KNIFE, g_ClawModel);

    g_Energy[id] = g_FlyTime;
    g_NextFreeze[id] = 0.0;
    g_LastThink[id] = get_gametime();
    g_LastButton[id] = 0;
    flag_unset(g_Flying, id);

    if (g_Glow)
        set_user_rendering(id, kRenderFxGlowShell, g_FxColor[0], g_FxColor[1], g_FxColor[2], kRenderNormal, g_GlowAmount);

    remove_task(id + TASK_AURA);
    if (g_Aura) set_task(AURA_INTERVAL, "task_aura", id + TASK_AURA, _, _, "b");
    remove_task(id + TASK_STATUS);
    set_task(STATUS_INTERVAL, "task_status", id + TASK_STATUS, _, _, "b");

    log_amx("[DRAGON] apply id=%d energy=%.1f", id, g_Energy[id]);
}

clear_dragon(id)
{
    remove_task(id + TASK_AURA);
    remove_task(id + TASK_APPLY);
    remove_task(id + TASK_STATUS);
    if (g_Glow && is_user_connected(id)) set_user_rendering(id);
    flag_unset(g_Flying, id);
    flag_unset(g_IsDragon, id);
}

/* ================================================================
 * ALL abilities in client_PreThink (engine) — the only place
 * where set_user_velocity and get_user_button are reliable in CS 1.6
 * ================================================================ */
public client_PreThink(id)
{
    if (!flag_get(g_IsDragon, id) || !is_user_alive(id))
        return PLUGIN_CONTINUE;

    new Float:now = get_gametime();
    new Float:dt = now - g_LastThink[id];
    g_LastThink[id] = now;
    if (dt < 0.0 || dt > 0.5) dt = 0.0;

    new button = get_user_button(id);
    new new_press = button & ~g_LastButton[id];
    g_LastButton[id] = button;

    /* freeze on new R or M2 press */
    if (new_press & (IN_RELOAD | IN_ATTACK2))
    {
        log_amx("[DRAGON] new press id=%d mask=0x%x", id, new_press);
        try_freeze(id);
    }

    /* ON GROUND: do nothing — engine performs a normal jump.
       Flight starts only when the player is airborne. */
    if (pev(id, pev_flags) & FL_ONGROUND)
    {
        if (flag_get(g_Flying, id))
            flag_unset(g_Flying, id);
        g_Energy[id] = floatmin(g_FlyTime, g_Energy[id] + dt * g_FlyRegen);
        return PLUGIN_CONTINUE;
    }

    /* IN AIR: fly only while JUMP is held */
    if (!(button & IN_JUMP))
    {
        if (flag_get(g_Flying, id))
        {
            flag_unset(g_Flying, id);
            log_amx("[DRAGON] id=%d STOP FLY (release)", id);
        }
        return PLUGIN_CONTINUE;
    }

    if (!flag_get(g_Flying, id))
    {
        if (g_Energy[id] <= FLY_START_MIN)
            return PLUGIN_CONTINUE;
        flag_set(g_Flying, id);
        if (g_Trail && g_Sprite)
            zpru_fx_trail(id, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
        log_amx("[DRAGON] id=%d START FLY energy=%.1f", id, g_Energy[id]);
    }

    new Float:fAim[3], Float:fVel[3];
    VelocityByAim(id, floatround(g_FlySpeed), fAim);
    fVel[0] = fAim[0];
    fVel[1] = fAim[1];
    fVel[2] = fAim[2];
    if (fVel[2] > -30.0 && fVel[2] < 30.0)
        fVel[2] = 30.0;
    set_user_velocity(id, fVel);

    g_Energy[id] -= dt;
    if (g_Energy[id] <= 0.0)
    {
        g_Energy[id] = 0.0;
        flag_unset(g_Flying, id);
        log_amx("[DRAGON] id=%d STOP FLY (energy)", id);
    }

    return PLUGIN_CONTINUE;
}

try_freeze(id)
{
    new Float:now = get_gametime();
    if (now < g_NextFreeze[id])
    {
        log_amx("[DRAGON] try_freeze COOLDOWN wait=%.1f", g_NextFreeze[id] - now);
        return;
    }

    new target, body;
    get_user_aiming(id, target, body, g_FreezeDist);

    /* fallback: trace from eye — WITHOUT IGNORE_MONSTERS, otherwise players are skipped */
    if (target < 1 || target > g_MaxPlayers)
    {
        new start_iv[3], Float:start[3], Float:end[3], Float:dir[3];
        get_user_origin(id, start_iv, 1);
        IVecFVec(start_iv, start);
        pev(id, pev_v_angle, dir);
        engfunc(EngFunc_MakeVectors, dir);
        global_get(glb_v_forward, dir);
        end[0] = start[0] + dir[0] * float(g_FreezeDist);
        end[1] = start[1] + dir[1] * float(g_FreezeDist);
        end[2] = start[2] + dir[2] * float(g_FreezeDist);
        new tr = 0;
        engfunc(EngFunc_TraceLine, start, end, 0, id, tr);
        target = get_tr2(tr, TR_pHit);
        log_amx("[DRAGON] try_freeze trace target=%d", target);
    }

    new from[3], to[3];
    get_user_origin(id, from, 1);
    get_user_origin(id, to, 3);
    from[2] -= 8;
    zpru_fx_beam(from, to, g_Sprite, g_IceColor[0], g_IceColor[1], g_IceColor[2], 14, 25, 5, 200);
    if (g_FreezeSound[0])
        emit_sound(id, CHAN_STATIC, g_FreezeSound, 1.0, ATTN_NORM, 0, PITCH_NORM);

    if (target < 1 || target > g_MaxPlayers || !is_user_alive(target)
        || zp_core_is_zombie(target) || flag_get(g_Frozen, target))
    {
        log_amx("[DRAGON] try_freeze MISS/invalid target=%d", target);
        g_NextFreeze[id] = now + 1.0;
        return;
    }

    freeze_target(target);
    g_NextFreeze[id] = now + g_FreezeCooldown;
    log_amx("[DRAGON] id=%d FROZE %d for %.1fs", id, target, g_FreezeTime);
}
freeze_target(target)
{
    flag_set(g_Frozen, target);
    set_user_rendering(target, kRenderFxGlowShell, g_IceColor[0], g_IceColor[1], g_IceColor[2], kRenderNormal, zpru_ui_glow_max());
    zpru_screen_flash(target, g_IceColor[0], g_IceColor[1], g_IceColor[2], 90, 1.0, floatmin(g_FreezeTime, 7.0));

    new origin[3];
    get_user_origin(target, origin);
    origin[2] -= 20;
    zpru_fx_ring(origin, g_Sprite, g_IceColor[0], g_IceColor[1], g_IceColor[2], 100, 6, 12);
    zpru_fx_sparks(origin);

    /* custom freeze - no ZP frost native, so damage still goes through */
    g_FrozenMaxspeed[target] = get_user_maxspeed(target);
    set_user_maxspeed(target, 1.0);
    set_pev(target, pev_gravity, 800.0);
    set_pev(target, pev_velocity, Float:{0.0, 0.0, 0.0});

    /* hold the freeze: zero velocity + maxspeed every 0.1s */
    remove_task(target + TASK_FREEZE_HOLD);
    set_task(0.1, "task_freeze_hold", target + TASK_FREEZE_HOLD, _, _, "b");

    remove_task(target + TASK_THAW);
    set_task(g_FreezeTime, "task_thaw", target + TASK_THAW);

    log_amx("[DRAGON] freeze_target id=%d custom (no damage block)", target);
}

public task_freeze_hold(taskid)
{
    new id = taskid - TASK_FREEZE_HOLD;
    if (!flag_get(g_Frozen, id) || !is_user_alive(id))
    {
        remove_task(taskid);
        return;
    }
    set_user_maxspeed(id, 1.0);
    set_pev(id, pev_velocity, Float:{0.0, 0.0, 0.0});
}

public task_thaw(taskid)
{
    new id = taskid - TASK_THAW;
    if (flag_get(g_Frozen, id)) thaw(id);
}
thaw(id)
{
    remove_task(id + TASK_THAW);
    remove_task(id + TASK_FREEZE_HOLD);
    flag_unset(g_Frozen, id);
    if (!is_user_connected(id)) return;

    if (is_user_alive(id))
    {
        set_user_maxspeed(id, g_FrozenMaxspeed[id] > 0.0 ? g_FrozenMaxspeed[id] : 250.0);
        set_pev(id, pev_gravity, g_Gravity);
        set_user_rendering(id);
        new origin[3];
        get_user_origin(id, origin);
        zpru_fx_flash(origin, g_IceColor[0], g_IceColor[1], g_IceColor[2], 25, 5, 25);
    }
}

/* status HUD */
public task_status(taskid)
{
    new id = taskid - TASK_STATUS;
    if (!is_user_alive(id)) { remove_task(taskid); return; }

    new pct = floatround(g_Energy[id] / g_FlyTime * 100.0);
    if (pct < 0) pct = 0;
    if (pct > 100) pct = 100;
    new Float:wait = g_NextFreeze[id] - get_gametime();

    zpru_hud_set(ZPRU_ZONE_RIGHT_MIDDLE, ZPRU_COLOR_ZOMBIE, 0.6);
    if (wait > 0.0)
        show_hudmessage(id, "%L", id, "ZPRU_MODE_DRAGON_STATUS_WAIT", pct, floatround(wait, floatround_ceil));
    else
        show_hudmessage(id, "%L", id, "ZPRU_MODE_DRAGON_STATUS_READY", pct);
}

/* damage */
public fw_TakeDamage(victim, inflictor, attacker, Float:damage, damagebits)
{
    if (attacker < 1 || attacker > g_MaxPlayers || victim == attacker || !is_user_alive(attacker))
        return HAM_IGNORED;

    if (flag_get(g_IsDragon, attacker) && !zp_core_is_zombie(victim) && inflictor == attacker)
    {
        log_amx("[DRAGON] TakeDamage attacker=%d victim=%d dmg=%.1f inflictor=%d is_dragon=1 victim_zombie=%d -> x%.1f",
            attacker, victim, damage, inflictor, zp_core_is_zombie(victim), g_DamageMult);
        SetHamParamFloat(4, damage * g_DamageMult);
        return HAM_HANDLED;
    }

    /* log other damage cases to see who is blocking */
    log_amx("[DRAGON] TakeDamage attacker=%d victim=%d dmg=%.1f inflictor=%d is_dragon=%d atk_zombie=%d victim_zombie=%d type=0x%x",
        attacker, victim, damage, inflictor, flag_get(g_IsDragon, attacker),
        zp_core_is_zombie(attacker), zp_core_is_zombie(victim), damagebits);
    return HAM_IGNORED;
}

public fw_Killed(victim, attacker, shouldgib)
{
    if (flag_get(g_Frozen, victim)) thaw(victim);
    if (!flag_get(g_IsDragon, victim)) return HAM_IGNORED;
    new origin[3];
    get_user_origin(victim, origin);
    origin[2] -= 20;
    zpru_fx_ring(origin, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2], 250, 8, 20);
    zpru_fx_flash(origin, g_FxColor[0], g_FxColor[1], g_FxColor[2], 50, 10, 15);
    remove_task(victim + TASK_AURA);
    remove_task(victim + TASK_STATUS);
    if (g_KillExplode) { SetHamParamInteger(3, 2); return HAM_HANDLED; }
    return HAM_IGNORED;
}

/* effects */
public task_aura(taskid)
{
    new id = taskid - TASK_AURA;
    if (!is_user_alive(id)) { remove_task(taskid); return; }
    new origin[3];
    get_user_origin(id, origin);
    zpru_fx_aura(origin, g_FxColor[0], g_FxColor[1], g_FxColor[2], g_AuraRadius);
}

start_effects()
{
    zpru_screen_flash(0, g_FxColor[0], g_FxColor[1], g_FxColor[2], g_FlashAlpha);
    if (g_PlaySounds) zpru_mode_play_sound(g_Sounds);
    if (g_ShowHud)
    {
        new name[32];
        get_user_name(g_Target, name, charsmax(name));
        zpru_mode_notice("ZPRU_MODE_DRAGON_NOTICE", name, ZPRU_COLOR_ZOMBIE);
    }
}

/* test */
yesno(id, bool:value, out[], len)
{
    if (value) formatex(out, len, "%L", id, "ZPRU_MODE_DRAGON_YES");
    else       formatex(out, len, "%L", id, "ZPRU_MODE_DRAGON_NO");
}
public cmd_test(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED;
    new arg[16];
    read_argv(1, arg, charsmax(arg));
    if (equali(arg, "start"))
    {
        if (g_ModeId < 0) console_print(id, "%L", id, "ZPRU_MODE_DRAGON_T_NOREG");
        else if (zp_gamemodes_get_current() != ZP_NO_GAME_MODE) console_print(id, "%L", id, "ZPRU_MODE_DRAGON_T_BUSY");
        else { console_print(id, "%L", id, "ZPRU_MODE_DRAGON_T_STARTING"); zp_gamemodes_start(g_ModeId); }
        return PLUGIN_HANDLED;
    }
    new yn[24], i, bosses, frozen;
    for (i = 1; i <= g_MaxPlayers; i++)
    {
        if (flag_get(g_IsDragon, i)) bosses++;
        if (flag_get(g_Frozen, i)) frozen++;
    }
    console_print(id, "%L", id, "ZPRU_MODE_DRAGON_T_HEADER", ZPRU_VERSION_STR);
    yesno(id, g_CfgOk, yn, charsmax(yn));
    console_print(id, "%L", id, "ZPRU_MODE_DRAGON_T_JSON", yn);
    console_print(id, "%L", id, "ZPRU_MODE_DRAGON_T_MODE", g_ZpName, g_ModeId, g_Chance, g_MinPlayers);
    console_print(id, "%L", id, "ZPRU_MODE_DRAGON_T_CURRENT", zp_gamemodes_get_current());
    yesno(id, bool:(g_Sprite != 0), yn, charsmax(yn));
    console_print(id, "%L", id, "ZPRU_MODE_DRAGON_T_SPRITE", g_SpriteName, yn);
    console_print(id, "%L", id, "ZPRU_MODE_DRAGON_T_LISTS", ArraySize(g_Models), ArraySize(g_Sounds));
    console_print(id, "%L", id, "ZPRU_MODE_DRAGON_T_FLY", g_FlySpeed, g_FlyTime, g_FlyRegen);
    console_print(id, "%L", id, "ZPRU_MODE_DRAGON_T_FREEZE", g_FreezeDist, g_FreezeCooldown, g_FreezeTime, g_FreezeSound);
    console_print(id, "%L", id, "ZPRU_MODE_DRAGON_T_BOSSES", bosses, frozen);
    console_print(id, "%L", id, "ZPRU_MODE_DRAGON_T_HELP");
    return PLUGIN_HANDLED;
}