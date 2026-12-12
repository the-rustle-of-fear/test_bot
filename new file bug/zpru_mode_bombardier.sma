/*
 * ZPRU Mode: Bombardier v4.0
 * v4.0:
 *   - per-effect settings: radius, kill_radius, damage, duration, knockback, force, count, min_hp
 *   - visible radius rings on every explosion (TE_BEAMCYLINDER, 1s life)
 *   - red kill-radius ring for explode/cluster
 *   - teleport with hull-check (4 corners + fallback up)
 *   - disarm uses DLLFunc_DropWeapon (weapon drops on ground, can be picked up)
 *   - poison: damage + duration + min_hp from JSON
 *   - slow effect removed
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
#include <cs_weap_restrict_api>
#include <cs_teams_api>
#include <zp50_core>
#include <zp50_gamemodes>
#include <zp50_deathmatch>
#include <zpru_mode>

#define LIBRARY_FIRE  "zp50_grenade_fire"
#define LIBRARY_FROST "zp50_grenade_frost"
native zp_grenade_fire_set(id, set);
native zp_grenade_frost_set(id, set);

#define PLUGIN_ID    "mode_bombardier"
#define TASK_APPLY      2300
#define TASK_AURA       2400
#define TASK_STATUS     2500
#define TASK_BOMB       2600
#define TASK_PSY        2650
#define TASK_IMIT       2700
#define TASK_MASK       2800
#define TASK_POISON     2950
#define TASK_DET_BOMB   3000
#define TASK_DET_PSY    3050
#define TASK_DET_IMIT   3100
#define TASK_CLUSTER    3200
#define TASK_TELEPORT_SETTLE  3300
#define MAX_CLUSTER     128

#define flag_get(%1,%2)   (%1 & (1 << (%2 & 31)))
#define flag_set(%1,%2)   %1 |= (1 << (%2 & 31))
#define flag_unset(%1,%2) %1 &= ~(1 << (%2 & 31))

const BOMB_MAGIC = 71717;
/* CS 1.6 Linux offsets (ReHLDS) */
const m_flNextPrimaryAttack   = 46;
const m_flNextSecondaryAttack = 47;
const PSY_MAGIC  = 71719;
const IMIT_MAGIC = 71718;

#define CARRIER_HE      0
#define CARRIER_FLASH   1
#define CARRIER_SMOKE   2
new const g_CarrierItem[3][]  = { "weapon_hegrenade", "weapon_flashbang", "weapon_smokegrenade" };
new const g_CarrierWpn[3]     = { CSW_HEGRENADE,      CSW_FLASHBANG,      CSW_SMOKEGRENADE };
new const g_CarrierModel[3][] = { "models/w_hegrenade.mdl", "models/w_flashbang.mdl", "models/w_smokegrenade.mdl" };

const Float:AURA_INTERVAL   = 0.2;
const Float:APPLY_DELAY     = 0.1;
const Float:STATUS_INTERVAL = 0.5;

enum _:EffectType
{
    EFFECT_EXPLODE = 0,
    EFFECT_FIRE,
    EFFECT_PUSH,
    EFFECT_POISON,
    EFFECT_CLUSTER,
    EFFECT_FROST,
    EFFECT_BLIND,
    EFFECT_DISARM,
    EFFECT_FLARE,
    EFFECT_COUNT
}
new const g_EffectKey[EFFECT_COUNT][] = {
    "explode", "fire", "push", "poison", "cluster",
    "frost", "blind", "disarm", "flare"
};
new const g_EffectLangKey[EFFECT_COUNT][] = {
    "ZPRU_MODE_BOMBARDIER_EFF_EXPLODE",
    "ZPRU_MODE_BOMBARDIER_EFF_FIRE",
    "ZPRU_MODE_BOMBARDIER_EFF_PUSH",
    "ZPRU_MODE_BOMBARDIER_EFF_POISON",
    "ZPRU_MODE_BOMBARDIER_EFF_CLUSTER",
    "ZPRU_MODE_BOMBARDIER_EFF_FROST",
    "ZPRU_MODE_BOMBARDIER_EFF_BLIND",
    "ZPRU_MODE_BOMBARDIER_EFF_DISARM",
    "ZPRU_MODE_BOMBARDIER_EFF_FLARE"
};

#define HE_EFF_FIRST    EFFECT_EXPLODE
#define HE_EFF_LAST     EFFECT_CLUSTER
#define PSY_EFF_FIRST   EFFECT_FROST
#define PSY_EFF_LAST    EFFECT_FLARE

enum _:SmokeType
{
    SMOKE_IMITATOR = 0,
    SMOKE_TELEPORT,
    SMOKE_COUNT
}
new const g_SmokeLangKey[SMOKE_COUNT][] = {
    "ZPRU_MODE_BOMBARDIER_SMOKE_IMIT",
    "ZPRU_MODE_BOMBARDIER_SMOKE_TP"
};

/* global config */
new g_ZpName[32] = "Bombardier Mode";
new g_Chance = 20, g_MinPlayers = 0;
new bool:g_AllowRespawn = false, bool:g_ShowHud = true, bool:g_PlaySounds = true;
new g_Health = 0, g_HealthPerPlayer = 1500;
new Float:g_Speed = 1.0, Float:g_Gravity = 0.8;
new bool:g_KillExplode = true, bool:g_ImmuneFrost = true, bool:g_ImmuneFire = false;
new Float:g_BombFuse = 1.5, Float:g_BombCooldown = 6.0, Float:g_PsyCooldown = 8.0;
/* global fallbacks used when a specific effect does not define its own value */
new g_BlastRadius = 320, g_KillRadius = 160, g_BlastDamage = 80, g_Knockback = 300;
new g_ExplodeSound[64] = "weapons/c4_explode1.wav";
new g_BombCarrierId = CARRIER_HE;
new g_PsyCarrierId  = CARRIER_FLASH;
new g_ImitCarrierId = CARRIER_SMOKE;
new bool:g_StripKnife = true;
new bool:g_Glow = true, g_GlowAmount = 15;
new bool:g_Aura = true, g_AuraRadius = 20, bool:g_BombTrail = true, bool:g_Shake = true;
new g_FlashAlpha = 60;
new g_FxColor[3];
new g_SpriteName[64] = "sprites/ledglow.spr";
new g_ExploSprite;
new bool:g_CfgOk;
new Array:g_Models, Array:g_Sounds;

/* per-effect settings */
new bool:g_EffectEnabled[EFFECT_COUNT];
new g_EffectWeight[EFFECT_COUNT];
new Float:g_EffectDuration[EFFECT_COUNT];
new Float:g_EffectRadius[EFFECT_COUNT];
new Float:g_EffectKillRadius[EFFECT_COUNT];
new g_EffectDamage[EFFECT_COUNT];
new g_EffectKnockback[EFFECT_COUNT];
new g_EffectForce[EFFECT_COUNT];
new g_EffectCount[EFFECT_COUNT];
new g_EffectMinHp[EFFECT_COUNT];
new g_LastHE  = -1;
new g_LastPsy = -1;

/* smoke pool */
new bool:g_ImitEnabled = true;
new g_ImitWeight = 60;
new Float:g_ImitCooldown = 15.0;
new Float:g_ImitDuration = 20.0;
new Float:g_ImitRadius = 300.0;
new bool:g_ImitSkipBots = true;
new bool:g_TeleportEnabled = true;
new g_TeleportWeight = 40;
new g_SmokeLast = -1;
new g_SmokeEffect[33];
new Array:g_HumanModels, Array:g_ZombieModels;
new g_MaskType[33];
new Float:g_MaskStart[33];

/* poison */
#define TASK_SILENCE   2980
new bool:g_Silenced[33];
new bool:g_PoisonActive[33];
new g_PoisonDamage[33];
new g_PoisonTicks[33];

/* state */
new g_ModeId = ZP_INVALID_GAME_MODE;
new g_Sprite;
new g_Target;
new g_IsBomber;
new g_MaxPlayers;
new Float:g_NextBomb[33], Float:g_NextPsy[33], Float:g_NextImit[33];
new bool:g_HadBomb[33], bool:g_HadPsy[33], bool:g_HadImit[33];
new g_BombEnt[33], g_PsyEnt[33], g_ImitEnt[33];
new g_BombEffect[33], g_PsyEffect[33];
new bool:g_PrevAllowInfect = true;

/* cluster pool */
new Float:g_ClOrigin[MAX_CLUSTER][3];
new g_ClOwner[MAX_CLUSTER];
new g_ClEnt[MAX_CLUSTER];
new g_ClNext = 0;

/* --------------------------------------------------------------- precache */
public plugin_precache()
{
    register_plugin("ZPRU Mode: Bombardier", ZPRU_VERSION_STR, "ZPRU");
    zpru_register_lang(PLUGIN_ID);
    g_MaxPlayers = get_maxplayers();
    g_Models       = ArrayCreate(32);
    g_Sounds       = ArrayCreate(64);
    g_HumanModels  = ArrayCreate(32);
    g_ZombieModels = ArrayCreate(32);
    zpru_ui_color(ZPRU_COLOR_ZOMBIE, g_FxColor[0], g_FxColor[1], g_FxColor[2]);
    load_config();

    if (g_SpriteName[0] && file_exists(g_SpriteName))
        g_Sprite = precache_model(g_SpriteName);
    if (file_exists("sprites/explode1.spr"))
        g_ExploSprite = precache_model("sprites/explode1.spr");

    if (g_ExplodeSound[0])
    {
        new p[80]; formatex(p, charsmax(p), "sound/%s", g_ExplodeSound);
        if (file_exists(p)) precache_sound(g_ExplodeSound);
        else g_ExplodeSound[0] = 0;
    }
    if (file_exists(g_CarrierModel[g_BombCarrierId])) precache_model(g_CarrierModel[g_BombCarrierId]);
    if (g_PsyCarrierId != g_BombCarrierId && file_exists(g_CarrierModel[g_PsyCarrierId]))
        precache_model(g_CarrierModel[g_PsyCarrierId]);
    if (g_ImitCarrierId != g_BombCarrierId && g_ImitCarrierId != g_PsyCarrierId
        && file_exists(g_CarrierModel[g_ImitCarrierId]))
        precache_model(g_CarrierModel[g_ImitCarrierId]);

    new i, model[32], full[80];
    for (i = ArraySize(g_Models) - 1; i >= 0; i--)
    {
        ArrayGetString(g_Models, i, model, charsmax(model));
        formatex(full, charsmax(full), "models/player/%s/%s.mdl", model, model);
        if (file_exists(full)) precache_model(full);
        else
        {
            log_amx("[ZPRU] Bombardier: model not found, removed from list");
            ArrayDeleteItem(g_Models, i);
        }
    }
    if (!ArraySize(g_Models))
        log_amx("[ZPRU] Bombardier: no valid player models, bombardier keeps ZP class model");

    zpru_mode_precache_sounds(g_Sounds);

    for (i = ArraySize(g_HumanModels) - 1; i >= 0; i--)
    {
        ArrayGetString(g_HumanModels, i, model, charsmax(model));
        formatex(full, charsmax(full), "models/player/%s/%s.mdl", model, model);
        if (file_exists(full)) precache_model(full);
        else ArrayDeleteItem(g_HumanModels, i);
    }
    for (i = ArraySize(g_ZombieModels) - 1; i >= 0; i--)
    {
        ArrayGetString(g_ZombieModels, i, model, charsmax(model));
        formatex(full, charsmax(full), "models/player/%s/%s.mdl", model, model);
        if (file_exists(full)) precache_model(full);
        else ArrayDeleteItem(g_ZombieModels, i);
    }

    g_ModeId = zp_gamemodes_register(g_ZpName);
}

public plugin_init()
{
    RegisterHam(Ham_Killed, "player", "fw_Killed");
    RegisterHamBots(Ham_Killed, "fw_Killed");
    RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage");
    RegisterHamBots(Ham_TakeDamage, "fw_TakeDamage");
	RegisterHam(Ham_TraceAttack, "player", "fw_TraceAttack");
	RegisterHamBots(Ham_TraceAttack, "fw_TraceAttack");
    RegisterHam(Ham_Think, "grenade", "fw_GrenadeThink");
	register_forward(FM_PlayerPreThink, "fw_PlayerPreThink");
    register_forward(FM_SetModel, "fw_SetModel");
	register_forward(FM_CmdStart, "fw_CmdStart");
    zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

public plugin_natives()
{
    set_module_filter("module_filter");
    set_native_filter("native_filter");
}
public module_filter(const module[])
{
    if (equal(module, LIBRARY_FIRE) || equal(module, LIBRARY_FROST)) return PLUGIN_HANDLED;
    return PLUGIN_CONTINUE;
}
public native_filter(const name[], index, trap)
{
    if (!trap) return PLUGIN_HANDLED;
    return PLUGIN_CONTINUE;
}

carrier_idx_from_name(const s[])
{
    if (equali(s, "he")) return CARRIER_HE;
    if (equali(s, "flash")) return CARRIER_FLASH;
    if (equali(s, "smoke")) return CARRIER_SMOKE;
    return -1;
}

/* --------------------------------------------------------------- config */
load_config()
{
    new i;
    for (i = 0; i < EFFECT_COUNT; i++)
    {
        g_EffectEnabled[i]    = true;
        g_EffectWeight[i]     = 10;
        g_EffectDuration[i]   = 0.0;
        g_EffectRadius[i]     = 0.0;
        g_EffectKillRadius[i] = 0.0;
        g_EffectDamage[i]     = 0;
        g_EffectKnockback[i]  = 0;
        g_EffectForce[i]      = 0;
        g_EffectCount[i]      = 0;
        g_EffectMinHp[i]      = 1;
    }
    g_EffectWeight[EFFECT_EXPLODE]    = 25;
    g_EffectWeight[EFFECT_FIRE]       = 20;
    g_EffectDuration[EFFECT_FIRE]     = 3.0;
    g_EffectWeight[EFFECT_PUSH]       = 15;
    g_EffectForce[EFFECT_PUSH]        = 900;
    g_EffectWeight[EFFECT_POISON]     = 5;
    g_EffectDuration[EFFECT_POISON]   = 8.0;
    g_EffectDamage[EFFECT_POISON]     = 40;
    g_EffectRadius[EFFECT_POISON]     = 600.0;
    g_EffectMinHp[EFFECT_POISON]      = 1;
    g_EffectWeight[EFFECT_CLUSTER]    = 15;
    g_EffectCount[EFFECT_CLUSTER]     = 5;
    g_EffectWeight[EFFECT_FROST]      = 25;
    g_EffectDuration[EFFECT_FROST]    = 2.0;
    g_EffectWeight[EFFECT_BLIND]      = 25;
    g_EffectDuration[EFFECT_BLIND]    = 3.0;
    g_EffectWeight[EFFECT_DISARM]     = 25;
    g_EffectWeight[EFFECT_FLARE]      = 25;
    g_EffectDuration[EFFECT_FLARE]    = 15.0;

    new JSON:j = zpru_cfg_load(PLUGIN_ID);
    if (j == Invalid_JSON || !json_is_object(j))
    {
        if (j != Invalid_JSON) json_free(j);
        log_amx("%L", LANG_SERVER, "ZPRU_MODE_BOMBARDIER_LOG_NOCONF", "mode_bombardier.json");
        ArrayPushString(g_Models, "gsg9");
        ArrayPushString(g_HumanModels, "gsg9");
        ArrayPushString(g_ZombieModels, "zombie_source");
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

    zpru_cfg_int(j, "bombardier.health", g_Health);
    zpru_cfg_int(j, "bombardier.health_per_player", g_HealthPerPlayer);
    zpru_cfg_float(j, "bombardier.speed", g_Speed);
    zpru_cfg_float(j, "bombardier.gravity", g_Gravity);
    zpru_cfg_bool(j, "bombardier.kill_explode", g_KillExplode);
    zpru_cfg_bool(j, "bombardier.immune_frost", g_ImmuneFrost);
    zpru_cfg_bool(j, "bombardier.immune_fire", g_ImmuneFire);
    zpru_cfg_float(j, "bombardier.bomb_fuse", g_BombFuse);
    zpru_cfg_float(j, "bombardier.bomb_cooldown", g_BombCooldown);
    zpru_cfg_float(j, "bombardier.psy_cooldown", g_PsyCooldown);
    zpru_cfg_int(j, "bombardier.blast_radius", g_BlastRadius);
    zpru_cfg_int(j, "bombardier.kill_radius", g_KillRadius);
    zpru_cfg_int(j, "bombardier.blast_damage", g_BlastDamage);
    zpru_cfg_int(j, "bombardier.knockback", g_Knockback);
    zpru_cfg_str(j, "bombardier.explode_sound", g_ExplodeSound, charsmax(g_ExplodeSound));
    zpru_cfg_list(j, "bombardier.models", g_Models);
    zpru_cfg_bool(j, "bombardier.strip_knife", g_StripKnife);

    new cw[16];
    zpru_cfg_str(j, "bombardier.bomb_carrier", cw, charsmax(cw));
    new ci = carrier_idx_from_name(cw); if (ci >= 0) g_BombCarrierId = ci;
    zpru_cfg_str(j, "bombardier.psy_carrier", cw, charsmax(cw));
    ci = carrier_idx_from_name(cw); if (ci >= 0) g_PsyCarrierId = ci;
    zpru_cfg_str(j, "bombardier.imit_carrier", cw, charsmax(cw));
    ci = carrier_idx_from_name(cw); if (ci >= 0) g_ImitCarrierId = ci;

    if (g_PsyCarrierId == g_BombCarrierId)
    {
        log_amx("[ZPRU] Bombardier: psy_carrier conflicts with bomb_carrier, disabled");
        g_PsyCarrierId = -1;
    }
    if (g_ImitCarrierId == g_BombCarrierId || g_ImitCarrierId == g_PsyCarrierId)
    {
        log_amx("[ZPRU] Bombardier: imit_carrier conflicts, disabled");
        g_ImitCarrierId = -1;
    }

    zpru_cfg_bool(j, "fx.glow", g_Glow);
    zpru_cfg_int(j, "fx.glow_amount", g_GlowAmount);
    zpru_cfg_bool(j, "fx.aura", g_Aura);
    zpru_cfg_int(j, "fx.aura_radius", g_AuraRadius);
    zpru_cfg_bool(j, "fx.bomb_trail", g_BombTrail);
    zpru_cfg_bool(j, "fx.shake", g_Shake);
    zpru_cfg_int(j, "fx.start_flash_alpha", g_FlashAlpha);
    zpru_cfg_str(j, "fx.sprite", g_SpriteName, charsmax(g_SpriteName));
    new cname[16];
    zpru_cfg_str(j, "fx.color", cname, charsmax(cname));
    zpru_color_by_name(cname, g_FxColor[0], g_FxColor[1], g_FxColor[2]);

    /* damage effects */
    if (json_object_has_value(j, "damage_effects", JSONObject))
    {
        new JSON:fx = json_object_get_value(j, "damage_effects");
        new ename[48], k;
        for (k = HE_EFF_FIRST; k <= HE_EFF_LAST; k++)
        {
            formatex(ename, charsmax(ename), "%s.enabled", g_EffectKey[k]);     zpru_cfg_bool(fx, ename, g_EffectEnabled[k]);
            formatex(ename, charsmax(ename), "%s.weight", g_EffectKey[k]);      zpru_cfg_int(fx, ename, g_EffectWeight[k]);
            formatex(ename, charsmax(ename), "%s.duration", g_EffectKey[k]);    zpru_cfg_float(fx, ename, g_EffectDuration[k]);
            formatex(ename, charsmax(ename), "%s.radius", g_EffectKey[k]);      zpru_cfg_float(fx, ename, g_EffectRadius[k]);
            formatex(ename, charsmax(ename), "%s.kill_radius", g_EffectKey[k]); zpru_cfg_float(fx, ename, g_EffectKillRadius[k]);
            formatex(ename, charsmax(ename), "%s.damage", g_EffectKey[k]);      zpru_cfg_int(fx, ename, g_EffectDamage[k]);
            formatex(ename, charsmax(ename), "%s.knockback", g_EffectKey[k]);   zpru_cfg_int(fx, ename, g_EffectKnockback[k]);
            formatex(ename, charsmax(ename), "%s.force", g_EffectKey[k]);       zpru_cfg_int(fx, ename, g_EffectForce[k]);
            formatex(ename, charsmax(ename), "%s.count", g_EffectKey[k]);       zpru_cfg_int(fx, ename, g_EffectCount[k]);
            formatex(ename, charsmax(ename), "%s.min_hp", g_EffectKey[k]);      zpru_cfg_int(fx, ename, g_EffectMinHp[k]);
        }
        json_free(fx);
    }
    /* psycho effects */
    if (json_object_has_value(j, "psycho_effects", JSONObject))
    {
        new JSON:fx = json_object_get_value(j, "psycho_effects");
        new ename[48], k;
        for (k = PSY_EFF_FIRST; k <= PSY_EFF_LAST; k++)
        {
            formatex(ename, charsmax(ename), "%s.enabled", g_EffectKey[k]);     zpru_cfg_bool(fx, ename, g_EffectEnabled[k]);
            formatex(ename, charsmax(ename), "%s.weight", g_EffectKey[k]);      zpru_cfg_int(fx, ename, g_EffectWeight[k]);
            formatex(ename, charsmax(ename), "%s.duration", g_EffectKey[k]);    zpru_cfg_float(fx, ename, g_EffectDuration[k]);
            formatex(ename, charsmax(ename), "%s.radius", g_EffectKey[k]);      zpru_cfg_float(fx, ename, g_EffectRadius[k]);
            formatex(ename, charsmax(ename), "%s.kill_radius", g_EffectKey[k]); zpru_cfg_float(fx, ename, g_EffectKillRadius[k]);
            formatex(ename, charsmax(ename), "%s.damage", g_EffectKey[k]);      zpru_cfg_int(fx, ename, g_EffectDamage[k]);
            formatex(ename, charsmax(ename), "%s.knockback", g_EffectKey[k]);   zpru_cfg_int(fx, ename, g_EffectKnockback[k]);
            formatex(ename, charsmax(ename), "%s.force", g_EffectKey[k]);       zpru_cfg_int(fx, ename, g_EffectForce[k]);
            formatex(ename, charsmax(ename), "%s.count", g_EffectKey[k]);       zpru_cfg_int(fx, ename, g_EffectCount[k]);
            formatex(ename, charsmax(ename), "%s.min_hp", g_EffectKey[k]);      zpru_cfg_int(fx, ename, g_EffectMinHp[k]);
        }
        json_free(fx);
    }

    zpru_cfg_bool(j, "smoke_effects.imitator.enabled", g_ImitEnabled);
    zpru_cfg_int(j, "smoke_effects.imitator.weight", g_ImitWeight);
    zpru_cfg_float(j, "smoke_effects.imitator.cooldown", g_ImitCooldown);
    zpru_cfg_float(j, "smoke_effects.imitator.duration", g_ImitDuration);
    zpru_cfg_float(j, "smoke_effects.imitator.radius", g_ImitRadius);
    zpru_cfg_bool(j, "smoke_effects.imitator.skip_bots", g_ImitSkipBots);
    zpru_cfg_bool(j, "smoke_effects.teleport.enabled", g_TeleportEnabled);
    zpru_cfg_int(j, "smoke_effects.teleport.weight", g_TeleportWeight);

    if (json_object_has_value(j, "smoke_effects.imitator.human_models", JSONArray))
    {
        new JSON:arr = json_object_get_value(j, "smoke_effects.imitator.human_models");
        new n = json_array_get_count(arr), s[32];
        for (i = 0; i < n; i++) { s[0] = 0; json_array_get_string(arr, i, s, charsmax(s)); if (s[0]) ArrayPushString(g_HumanModels, s); }
        json_free(arr);
    }
    if (json_object_has_value(j, "smoke_effects.imitator.zombie_models", JSONArray))
    {
        new JSON:arr = json_object_get_value(j, "smoke_effects.imitator.zombie_models");
        new n = json_array_get_count(arr), s[32];
        for (i = 0; i < n; i++) { s[0] = 0; json_array_get_string(arr, i, s, charsmax(s)); if (s[0]) ArrayPushString(g_ZombieModels, s); }
        json_free(arr);
    }
    json_free(j);

    if (!ArraySize(g_HumanModels))
    {
        ArrayPushString(g_HumanModels, "gsg9");
        ArrayPushString(g_HumanModels, "urban");
        ArrayPushString(g_HumanModels, "sas");
        ArrayPushString(g_HumanModels, "gign");
    }
    if (!ArraySize(g_ZombieModels)) ArrayPushString(g_ZombieModels, "zombie_source");

    g_GlowAmount  = clamp(g_GlowAmount, 0, zpru_ui_glow_max());
    g_AuraRadius  = clamp(g_AuraRadius, 1, 255);
    g_FlashAlpha  = clamp(g_FlashAlpha, 0, 255);
    g_KillRadius  = clamp(g_KillRadius, 16, 3000);
    g_BlastRadius = clamp(g_BlastRadius, g_KillRadius, 3000);
    g_BlastDamage = max(g_BlastDamage, 0);
    g_Knockback   = max(g_Knockback, 0);
    if (g_BombFuse < 0.3)     g_BombFuse = 0.3;
    if (g_BombCooldown < 0.5) g_BombCooldown = 0.5;
    if (g_PsyCooldown < 0.5)  g_PsyCooldown = 0.5;
    if (g_ImitCooldown < 1.0) g_ImitCooldown = 1.0;
    if (g_ImitDuration < 1.0) g_ImitDuration = 1.0;
    if (g_Speed <= 0.0)       g_Speed = 1.0;
    if (!ArraySize(g_Models)) ArrayPushString(g_Models, "gsg9");
    for (i = 0; i < EFFECT_COUNT; i++)
        if (g_EffectWeight[i] < 0) g_EffectWeight[i] = 0;
    if (g_EffectCount[EFFECT_CLUSTER] < 1) g_EffectCount[EFFECT_CLUSTER] = 5;
    if (g_EffectCount[EFFECT_CLUSTER] > 10) g_EffectCount[EFFECT_CLUSTER] = 10;
}

/* --------------------------------------------------------------- ZP forwards */
public zp_fw_deathmatch_respawn_pre(id)
{
    if (zp_gamemodes_get_current() != g_ModeId) return PLUGIN_CONTINUE;
    return g_AllowRespawn ? PLUGIN_CONTINUE : PLUGIN_HANDLED;
}
public zp_fw_core_spawn_post(id)
{
    if (flag_get(g_IsBomber, id)) clear_bomber(id);
    clear_mask(id);
    clear_poison(id);
    clear_silence(id);
    if (zp_gamemodes_get_current() == g_ModeId) zp_core_respawn_as_zombie(id, false);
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
    flag_set(g_IsBomber, g_Target);
    zp_core_force_infect(g_Target);
    set_task(APPLY_DELAY, "task_apply", g_Target + TASK_APPLY);
    new id;
    for (id = 1; id <= g_MaxPlayers; id++)
        if (is_user_alive(id) && !flag_get(g_IsBomber, id))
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
        if (flag_get(g_IsBomber, id)) clear_bomber(id);
        clear_mask(id);
        clear_poison(id);
        clear_silence(id);
    }
}
public zp_fw_core_infect_post(id, attacker)
{
    if (flag_get(g_IsBomber, id)) { clear_mask(id); apply_bomber(id); }
    else clear_mask(id);
}
public zp_fw_core_cure(id, attacker)
{
    if (flag_get(g_IsBomber, id)) clear_bomber(id);
    clear_mask(id);
}
public zp_fw_grenade_frost_pre(id)
{
    if (g_ImmuneFrost && flag_get(g_IsBomber, id)) return PLUGIN_HANDLED;
    return PLUGIN_CONTINUE;
}
public zp_fw_grenade_fire_pre(id)
{
    if (g_ImmuneFire && flag_get(g_IsBomber, id)) return PLUGIN_HANDLED;
    return PLUGIN_CONTINUE;
}
public client_disconnected(id)
{
    if (flag_get(g_IsBomber, id)) clear_bomber(id);
    clear_mask(id);
    clear_poison(id);
    clear_silence(id);
}

/* ---------------------------------------------------------- bombardier kit */
public task_apply(taskid) { apply_bomber(taskid - TASK_APPLY); }

apply_bomber(id)
{
    if (!is_user_alive(id) || !flag_get(g_IsBomber, id)) return;

    new hp = (g_Health > 0) ? g_Health : g_HealthPerPlayer * zpru_alive_count();
    set_user_health(id, hp);
    set_user_gravity(id, g_Gravity);
    cs_set_player_maxspeed(id, g_Speed, true);

    if (ArraySize(g_Models) > 0)
    {
        new model[32], full[80];
        ArrayGetString(g_Models, random_num(0, ArraySize(g_Models) - 1), model, charsmax(model));
        formatex(full, charsmax(full), "models/player/%s/%s.mdl", model, model);
        if (file_exists(full)) cs_set_player_model(id, model);
    }

    new weapons = (1 << g_CarrierWpn[g_BombCarrierId]);
    if (g_PsyCarrierId >= 0)  weapons |= (1 << g_CarrierWpn[g_PsyCarrierId]);
    if (g_ImitCarrierId >= 0) weapons |= (1 << g_CarrierWpn[g_ImitCarrierId]);
    if (!g_StripKnife)        weapons |= (1 << CSW_KNIFE);

    cs_set_player_weap_restrict(id, true, weapons, g_CarrierWpn[g_BombCarrierId]);

    if (g_StripKnife)
    {
        new ent;
        while ((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", "weapon_knife")))
        {
            if (pev(ent, pev_owner) != id) continue;
            if (get_user_weapon(id) == CSW_KNIFE)
                ExecuteHamB(Ham_Weapon_RetireWeapon, ent);
            if (!ExecuteHamB(Ham_RemovePlayerItem, id, ent)) break;
            ExecuteHamB(Ham_Item_Kill, ent);
            set_pev(id, pev_weapons, pev(id, pev_weapons) & ~(1 << CSW_KNIFE));
            break;
        }
    }

    give_bomb(id);  g_HadBomb[id] = user_has_weapon(id, g_CarrierWpn[g_BombCarrierId]) ? true : false;
    if (g_PsyCarrierId >= 0)  { give_psy(id);  g_HadPsy[id]  = user_has_weapon(id, g_CarrierWpn[g_PsyCarrierId]) ? true : false; }
    if (g_ImitCarrierId >= 0) { give_imit(id); g_HadImit[id] = user_has_weapon(id, g_CarrierWpn[g_ImitCarrierId]) ? true : false; }

    if (g_Glow)
        set_user_rendering(id, kRenderFxGlowShell, g_FxColor[0], g_FxColor[1], g_FxColor[2], kRenderNormal, g_GlowAmount);
    else
        set_user_rendering(id);

    remove_task(id + TASK_AURA);
    if (g_Aura) set_task(AURA_INTERVAL, "task_aura", id + TASK_AURA, _, _, "b");
    remove_task(id + TASK_STATUS);
    set_task(STATUS_INTERVAL, "task_status", id + TASK_STATUS, _, _, "b");
}

clear_bomber(id)
{
    remove_task(id + TASK_AURA);
    remove_task(id + TASK_APPLY);
    remove_task(id + TASK_STATUS);
    remove_task(id + TASK_BOMB);
    remove_task(id + TASK_PSY);
    remove_task(id + TASK_IMIT);
    remove_task(id + TASK_MASK);
    remove_task(id + TASK_DET_BOMB);
    remove_task(id + TASK_DET_PSY);
    remove_task(id + TASK_DET_IMIT);
	remove_task(id + TASK_TELEPORT_SETTLE);
    g_BombEnt[id] = 0; g_PsyEnt[id] = 0; g_ImitEnt[id] = 0;
    g_BombEffect[id] = -1; g_PsyEffect[id] = -1;
    g_MaskStart[id] = 0.0;
    if (g_Glow && is_user_connected(id)) set_user_rendering(id);
    flag_unset(g_IsBomber, id);
    g_HadBomb[id] = false; g_HadPsy[id] = false; g_HadImit[id] = false;
}

give_carrier(id, carrier_id)
{
    if (carrier_id < 0) return;
    if (!is_user_alive(id) || !flag_get(g_IsBomber, id)) return;
    new wid = g_CarrierWpn[carrier_id];
    if (user_has_weapon(id, wid)) return;
    give_item(id, g_CarrierItem[carrier_id]);
    engclient_cmd(id, g_CarrierItem[carrier_id]);
}

give_bomb(id)
{
    give_carrier(id, g_BombCarrierId);
    g_NextBomb[id] = 0.0;
    g_BombEffect[id] = pick_effect(HE_EFF_FIRST, HE_EFF_LAST, g_LastHE);
    g_LastHE = g_BombEffect[id];
}
give_psy(id)
{
    give_carrier(id, g_PsyCarrierId);
    g_NextPsy[id] = 0.0;
    g_PsyEffect[id] = pick_effect(PSY_EFF_FIRST, PSY_EFF_LAST, g_LastPsy);
    g_LastPsy = g_PsyEffect[id];
}
give_imit(id)
{
    give_carrier(id, g_ImitCarrierId);
    g_NextImit[id] = 0.0;
    g_SmokeEffect[id] = pick_smoke_effect();
}

public task_regive_bomb(taskid) { give_bomb(taskid - TASK_BOMB); }
public task_regive_psy(taskid)  { give_psy(taskid - TASK_PSY); }
public task_regive_imit(taskid) { give_imit(taskid - TASK_IMIT); }

/* ------------------------------------------------------------- detonation */
public grenade_throw(id, gid, wid)
{
    if (!is_user_alive(id) || !flag_get(g_IsBomber, id)) return;
    if (!pev_valid(gid)) return;

    new magic = 0;
    if (wid == g_CarrierWpn[g_BombCarrierId]) magic = BOMB_MAGIC;
    else if (g_PsyCarrierId >= 0 && wid == g_CarrierWpn[g_PsyCarrierId]) magic = PSY_MAGIC;
    else if (g_ImitCarrierId >= 0 && wid == g_CarrierWpn[g_ImitCarrierId]) magic = IMIT_MAGIC;
    else return;

    set_pev(gid, pev_flTimeStepSound, magic);
    set_pev(gid, pev_iuser4, magic);
    set_pev(gid, pev_dmgtime, get_gametime() + 999.0);

    new Float:color[3];
    color[0] = float(g_FxColor[0]); color[1] = float(g_FxColor[1]); color[2] = float(g_FxColor[2]);
    set_pev(gid, pev_rendermode, kRenderNormal);
    set_pev(gid, pev_renderfx, kRenderFxGlowShell);
    set_pev(gid, pev_rendercolor, color);
    set_pev(gid, pev_renderamt, float(zpru_ui_glow_max()));
    if (g_BombTrail)
        zpru_fx_trail(gid, g_Sprite, g_FxColor[0], g_FxColor[1], g_FxColor[2], 8, 10);

    if (magic == BOMB_MAGIC)
    {
        g_BombEnt[id] = gid;
        remove_task(id + TASK_DET_BOMB);
        set_task(g_BombFuse, "task_detonate_bomb", id + TASK_DET_BOMB);
        g_NextBomb[id] = get_gametime() + g_BombCooldown;
        remove_task(id + TASK_BOMB);
        set_task(g_BombCooldown, "task_regive_bomb", id + TASK_BOMB);
    }
    else if (magic == PSY_MAGIC)
    {
        g_PsyEnt[id] = gid;
        remove_task(id + TASK_DET_PSY);
        set_task(g_BombFuse, "task_detonate_psy", id + TASK_DET_PSY);
        g_NextPsy[id] = get_gametime() + g_PsyCooldown;
        remove_task(id + TASK_PSY);
        set_task(g_PsyCooldown, "task_regive_psy", id + TASK_PSY);
    }
    else
    {
        g_ImitEnt[id] = gid;
        remove_task(id + TASK_DET_IMIT);
        set_task(g_BombFuse, "task_detonate_imit", id + TASK_DET_IMIT);
        g_NextImit[id] = get_gametime() + g_ImitCooldown;
        remove_task(id + TASK_IMIT);
        set_task(g_ImitCooldown, "task_regive_imit", id + TASK_IMIT);
    }
}

public task_detonate_bomb(taskid)
{
    new id = taskid - TASK_DET_BOMB;
    new ent = g_BombEnt[id]; g_BombEnt[id] = 0;
    if (!pev_valid(ent)) return;
    new effect = g_BombEffect[id];
    if (effect < HE_EFF_FIRST || effect > HE_EFF_LAST)
    {
        effect = pick_effect(HE_EFF_FIRST, HE_EFF_LAST, g_LastHE);
        g_LastHE = effect;
    }
    detonate_he(ent, effect);
    engfunc(EngFunc_RemoveEntity, ent);
}
public task_detonate_psy(taskid)
{
    new id = taskid - TASK_DET_PSY;
    new ent = g_PsyEnt[id]; g_PsyEnt[id] = 0;
    if (!pev_valid(ent)) return;
    new effect = g_PsyEffect[id];
    if (effect < PSY_EFF_FIRST || effect > PSY_EFF_LAST)
    {
        effect = pick_effect(PSY_EFF_FIRST, PSY_EFF_LAST, g_LastPsy);
        g_LastPsy = effect;
    }
    detonate_psy(ent, effect);
    engfunc(EngFunc_RemoveEntity, ent);
}
public task_detonate_imit(taskid)
{
    new id = taskid - TASK_DET_IMIT;
    new ent = g_ImitEnt[id]; g_ImitEnt[id] = 0;
    if (!pev_valid(ent)) return;
    detonate_smoke(ent);
    engfunc(EngFunc_RemoveEntity, ent);
}

public fw_GrenadeThink(ent) { return HAM_IGNORED; }
public fw_SetModel(ent, const model[]) { return FMRES_IGNORED; }

/* ------------------------------------------------------------- draw radius */
draw_radius(const Float:origin[3], Float:radius, r, g, b, life)
{
    if (radius < 16.0 || !g_Sprite) return;
    new iorigin[3];
    FVecIVec(origin, iorigin);
    message_begin(MSG_BROADCAST, SVC_TEMPENTITY);
    write_byte(TE_BEAMCYLINDER);
    write_coord(iorigin[0]);
    write_coord(iorigin[1]);
    write_coord(iorigin[2] - 20);
    write_coord(iorigin[0]);
    write_coord(iorigin[1]);
    write_coord(iorigin[2] + floatround(radius));
    write_short(g_Sprite);
    write_byte(0);
    write_byte(0);
    write_byte(life);
    write_byte(clamp(floatround(radius / 8.0), 4, 40));
    write_byte(0);
    write_byte(r); write_byte(g); write_byte(b);
    write_byte(200);
    write_byte(0);
    message_end();
}

/* ------------------------------------------------------------- detonate */
detonate_he(ent, effect)
{
    new Float:origin[3], iorigin[3];
    pev(ent, pev_origin, origin);
    FVecIVec(origin, iorigin);
    new owner = pev(ent, pev_owner);
    if (owner < 1 || owner > g_MaxPlayers || !is_user_connected(owner)) owner = 0;

    /* explosion sprite */
    if (g_ExploSprite)
    {
        message_begin(MSG_PVS, SVC_TEMPENTITY, iorigin);
        write_byte(TE_EXPLOSION);
        write_coord(iorigin[0]); write_coord(iorigin[1]); write_coord(iorigin[2]);
        write_short(g_ExploSprite);
        write_byte(30); write_byte(15); write_byte(0);
        message_end();
    }

    /* visible radius ring */
    new Float:eff_r = (g_EffectRadius[effect] > 0.0) ? g_EffectRadius[effect] : float(g_BlastRadius);
    draw_radius(origin, eff_r, g_FxColor[0], g_FxColor[1], g_FxColor[2], 10);

    /* red kill-radius ring for explode/cluster */
    if (effect == EFFECT_EXPLODE || effect == EFFECT_CLUSTER)
    {
        new Float:kr = (g_EffectKillRadius[effect] > 0.0) ? g_EffectKillRadius[effect] : float(g_KillRadius);
        draw_radius(origin, kr, 255, 0, 0, 10);
    }

    zpru_fx_flash(iorigin, g_FxColor[0], g_FxColor[1], g_FxColor[2], 60, 12, 15);
    zpru_fx_sparks(iorigin);
    if (g_ExplodeSound[0])
        engfunc(EngFunc_EmitAmbientSound, 0, origin, g_ExplodeSound, 1.0, ATTN_NORM, 0, PITCH_NORM);

    apply_effect(effect, origin, ent, owner);
}

detonate_psy(ent, effect)
{
    new Float:origin[3], iorigin[3];
    pev(ent, pev_origin, origin);
    FVecIVec(origin, iorigin);
    new owner = pev(ent, pev_owner);
    if (owner < 1 || owner > g_MaxPlayers || !is_user_connected(owner)) owner = 0;

    if (g_ExploSprite)
    {
        message_begin(MSG_PVS, SVC_TEMPENTITY, iorigin);
        write_byte(TE_EXPLOSION);
        write_coord(iorigin[0]); write_coord(iorigin[1]); write_coord(iorigin[2]);
        write_short(g_ExploSprite);
        write_byte(25); write_byte(12); write_byte(0);
        message_end();
    }

    new Float:eff_r = (g_EffectRadius[effect] > 0.0) ? g_EffectRadius[effect] : float(g_BlastRadius);
    draw_radius(origin, eff_r, g_FxColor[0], g_FxColor[1], g_FxColor[2], 10);
    zpru_fx_sparks(iorigin);

    apply_effect(effect, origin, ent, owner);
}

detonate_smoke(ent)
{
    new Float:origin[3], iorigin[3];
    pev(ent, pev_origin, origin);
    FVecIVec(origin, iorigin);
    new owner = pev(ent, pev_owner);
    if (owner < 1 || owner > g_MaxPlayers || !is_user_connected(owner)) owner = 0;

    new effect = (owner >= 1 && owner <= g_MaxPlayers) ? g_SmokeEffect[owner] : SMOKE_IMITATOR;

    if (effect == SMOKE_TELEPORT)
    {
        draw_radius(origin, 60.0, 50, 50, 255, 8);
        do_teleport(origin, owner);
    }
    else
    {
        draw_radius(origin, g_ImitRadius, g_FxColor[0], g_FxColor[1], g_FxColor[2], 10);
        zpru_fx_sparks(iorigin);
        do_imitator(origin, owner);
    }
}

/* ------------------------------------------------------------- teleport */
do_teleport(const Float:origin[3], owner)
{
    if (owner < 1 || owner > g_MaxPlayers) return;
    if (!is_user_alive(owner)) return;

    new Float:start[3], Float:end[3], Float:dest[3];
    new tr = 0;
    new bool:placed = false;

    start[0] = origin[0]; start[1] = origin[1]; start[2] = origin[2] + 500.0;
    end[0]   = origin[0]; end[1]   = origin[1]; end[2]   = origin[2] - 500.0;

    /* attempt 1: standing player */
    engfunc(EngFunc_TraceHull, start, end, 0, HULL_HUMAN, owner, tr);
    if (!get_tr2(tr, TR_StartSolid) && !get_tr2(tr, TR_AllSolid))
    {
        get_tr2(tr, TR_vecEndPos, dest);
        placed = true;
    }

    /* attempt 2: ducked player */
    if (!placed)
    {
        engfunc(EngFunc_TraceHull, start, end, 0, HULL_HEAD, owner, tr);
        if (!get_tr2(tr, TR_StartSolid) && !get_tr2(tr, TR_AllSolid))
        {
            get_tr2(tr, TR_vecEndPos, dest);
            placed = true;
        }
    }

    /* attempt 3: 80 units up as last resort */
    if (!placed)
    {
        dest[0] = origin[0]; dest[1] = origin[1]; dest[2] = origin[2] + 80.0;
        if (is_hull_vacant(dest, HULL_HEAD))
            placed = true;
    }

    if (!placed)
    {
		new msg[128];
		formatex(msg, charsmax(msg), "%L", owner, "ZPRU_MODE_BOMBARDIER_TP_FAIL");
		client_print(owner, print_chat, "%s", msg);
        return;
    }

    /* place player EXACTLY at floor, no +2, no anti-stick loop */
    engfunc(EngFunc_SetOrigin, owner, dest);
    set_pev(owner, pev_velocity, Float:{0.0, 0.0, 0.0});
    set_pev(owner, pev_flags, pev(owner, pev_flags) & ~FL_ONGROUND);

    /* kill any leftover velocity 100ms later */
    remove_task(owner + TASK_TELEPORT_SETTLE);
    set_task(0.1, "task_teleport_settle", owner + TASK_TELEPORT_SETTLE);

    message_begin(MSG_ONE_UNRELIABLE, get_user_msgid("ScreenFade"), _, owner);
    write_short(floatround(0.3 * 4096.0));
    write_short(floatround(0.15 * 4096.0));
    write_short(0x0000);
    write_byte(50); write_byte(50); write_byte(200);
    write_byte(150);
    message_end();

    new msg[128];
	formatex(msg, charsmax(msg), "%L", owner, "ZPRU_MODE_BOMBARDIER_TP_DONE");
	client_print(owner, print_chat, "%s", msg);
}

public task_teleport_settle(taskid)
{
    new id = taskid - TASK_TELEPORT_SETTLE;
    if (!is_user_alive(id)) return;
    set_pev(id, pev_velocity, Float:{0.0, 0.0, 0.0});
}

stock bool:is_hull_vacant(const Float:origin[3], hull)
{
    new tr = 0;
    engfunc(EngFunc_TraceHull, origin, origin, 0, hull, 0, tr);
    if (!get_tr2(tr, TR_StartSolid) && !get_tr2(tr, TR_AllSolid) && get_tr2(tr, TR_InOpen))
        return true;
    return false;
}


/* distance-only check for the bombardier himself (zombies are filtered out by in_blast) */
stock bool:is_in_imit_radius(id, const Float:origin[3], Float:radius)
{
    if (!is_user_alive(id)) return false;
    new Float:v[3];
    pev(id, pev_origin, v);
    return (get_distance_f(origin, v) <= radius);
}

/* ------------------------------------------------------------- imitator */
do_imitator(const Float:origin[3], owner)
{
    /* bombardier -> human ONLY if he is inside the cloud */
    if (owner >= 1 && owner <= g_MaxPlayers && is_user_alive(owner)
        && flag_get(g_IsBomber, owner) && g_MaskType[owner] == 0
        && ArraySize(g_HumanModels) > 0
        && is_in_imit_radius(owner, origin, g_ImitRadius))
    {
        new model[32];
        ArrayGetString(g_HumanModels, random_num(0, ArraySize(g_HumanModels) - 1), model, charsmax(model));
        cs_set_player_model(owner, model);
        g_MaskType[owner] = 1;
        g_MaskStart[owner] = get_gametime();
        set_user_rendering(owner, kRenderFxNone, 0, 0, 0, kRenderNormal, 0);
        remove_task(owner + TASK_AURA);
        remove_task(owner + TASK_MASK);
        set_task(g_ImitDuration, "task_clear_mask", owner + TASK_MASK);
        client_print(owner, print_chat, "%L", owner, "ZPRU_MODE_BOMBARDIER_IMIT_ON", floatround(g_ImitDuration));
    }

    /* humans in radius -> zombie model */
    if (ArraySize(g_ZombieModels) == 0) return;
    new id, model[32];
    for (id = 1; id <= g_MaxPlayers; id++)
    {
        if (id == owner) continue;
        if (!is_user_alive(id) || zp_core_is_zombie(id)) continue;
        if (g_ImitSkipBots && is_user_bot(id)) continue;
        if (g_MaskType[id] != 0) continue;
        if (!in_blast(id, origin, g_ImitRadius)) continue;
        ArrayGetString(g_ZombieModels, random_num(0, ArraySize(g_ZombieModels) - 1), model, charsmax(model));
        cs_set_player_model(id, model);
        g_MaskType[id] = 2;
        g_MaskStart[id] = get_gametime();
        remove_task(id + TASK_MASK);
        set_task(g_ImitDuration, "task_clear_mask", id + TASK_MASK);
        client_print(id, print_chat, "%L", id, "ZPRU_MODE_BOMBARDIER_IMIT_ZOMBIE", floatround(g_ImitDuration));
    }
}


/* ------------------------------------------------------------- effect pick */
pick_effect(first, last, last_pick)
{
    new total, pool[EFFECT_COUNT], n, i;
    for (i = first; i <= last; i++)
    {
        if (!g_EffectEnabled[i] || g_EffectWeight[i] <= 0) continue;
        if (i == last_pick && (last - first) > 0) continue;
        total += g_EffectWeight[i];
        pool[n++] = i;
    }
    if (n == 0)
    {
        for (i = first; i <= last; i++)
            if (g_EffectEnabled[i] && g_EffectWeight[i] > 0) { pool[n++] = i; total += g_EffectWeight[i]; }
        if (n == 0) return first;
    }
    new r = random_num(1, total);
    for (i = 0; i < n; i++)
    {
        r -= g_EffectWeight[pool[i]];
        if (r <= 0) return pool[i];
    }
    return pool[n - 1];
}

pick_smoke_effect()
{
    new cand[SMOKE_COUNT], w[SMOKE_COUNT], n = 0, i;
    if (g_ImitEnabled)     { cand[n] = SMOKE_IMITATOR; w[n] = g_ImitWeight; n++; }
    if (g_TeleportEnabled) { cand[n] = SMOKE_TELEPORT; w[n] = g_TeleportWeight; n++; }
    if (n == 0) return SMOKE_IMITATOR;
    if (n == 1) return cand[0];
    new total;
    for (i = 0; i < n; i++)
        if (cand[i] != g_SmokeLast) total += w[i];
    if (total <= 0) return cand[0];
    new r = random_num(1, total);
    for (i = 0; i < n; i++)
    {
        if (cand[i] == g_SmokeLast) continue;
        r -= w[i];
        if (r <= 0) { g_SmokeLast = cand[i]; return cand[i]; }
    }
    return cand[0];
}

/* ------------------------------------------------------------- apply */
apply_effect(effect, const Float:origin[3], ent, owner)
{
    switch (effect)
    {
        case EFFECT_EXPLODE: eff_explode(origin, ent, owner);
        case EFFECT_FIRE:    eff_fire(origin);
        case EFFECT_PUSH:    eff_push(origin);
        case EFFECT_POISON:  eff_poison(origin);
        case EFFECT_CLUSTER: eff_cluster(origin, owner);
        case EFFECT_FROST:   eff_frost(origin);
        case EFFECT_BLIND:   eff_blind(origin);
        case EFFECT_DISARM:  eff_disarm(origin);
        case EFFECT_FLARE:   eff_flare(origin);
    }
}

bool:in_blast(id, const Float:origin[3], Float:radius)
{
    if (!is_user_alive(id) || zp_core_is_zombie(id)) return false;
    new Float:v[3], Float:frac;
    pev(id, pev_origin, v);
    if (get_distance_f(origin, v) > radius) return false;
    engfunc(EngFunc_TraceLine, origin, v, IGNORE_MONSTERS, 0, 0);
    get_tr2(0, TR_flFraction, frac);
    return (frac >= 1.0);
}

Float:eff_radius(effect)
{
    return (g_EffectRadius[effect] > 0.0) ? g_EffectRadius[effect] : float(g_BlastRadius);
}
Float:eff_kill_radius(effect)
{
    return (g_EffectKillRadius[effect] > 0.0) ? g_EffectKillRadius[effect] : float(g_KillRadius);
}
eff_damage(effect)
{
    return (g_EffectDamage[effect] > 0) ? g_EffectDamage[effect] : g_BlastDamage;
}
eff_knockback(effect)
{
    return (g_EffectKnockback[effect] > 0) ? g_EffectKnockback[effect] : g_Knockback;
}

eff_explode(const Float:origin[3], ent, owner)
{
	if (ent != 0 && !pev_valid(ent)) ent = 0;
    new Float:radius = eff_radius(EFFECT_EXPLODE);
    new Float:kr     = eff_kill_radius(EFFECT_EXPLODE);
    new dmg          = eff_damage(EFFECT_EXPLODE);
    new kb           = eff_knockback(EFFECT_EXPLODE);
    new id, Float:vorigin[3], Float:vel[3], Float:dir[3], Float:dist, Float:power, i;
    for (id = 1; id <= g_MaxPlayers; id++)
    {
        if (!in_blast(id, origin, radius)) continue;
        pev(id, pev_origin, vorigin);
        dist = get_distance_f(origin, vorigin);
        if (g_Shake) zpru_fx_shake(id);
        if (dist <= kr) { ExecuteHamB(Ham_Killed, id, owner, 2); continue; }
        power = 1.0 - (dist - kr) / (radius - kr);
        if (power < 0.0) power = 0.0;
        if (dmg > 0)
            ExecuteHamB(Ham_TakeDamage, id, ent, owner, float(dmg) * power, DMG_BLAST);
        if (kb > 0 && is_user_alive(id))
        {
            for (i = 0; i < 3; i++) dir[i] = vorigin[i] - origin[i];
            new Float:len = floatsqroot(dir[0]*dir[0] + dir[1]*dir[1] + dir[2]*dir[2]);
            if (len > 1.0)
            {
                pev(id, pev_velocity, vel);
                for (i = 0; i < 3; i++) vel[i] += dir[i] / len * float(kb) * power;
                vel[2] += 120.0 * power;
                set_pev(id, pev_velocity, vel);
            }
        }
    }
}

eff_cluster(const Float:origin[3], owner)
{
    new Float:radius = eff_radius(EFFECT_CLUSTER);
    new count = g_EffectCount[EFFECT_CLUSTER];
    if (count < 1) count = 5;

    for (new i = 0; i < count; i++)
    {
        new Float:angle = random_float(0.0, 6.28318);
        new Float:dist  = random_float(radius * 0.3, radius * 0.8);
        new Float:pos[3], Float:endpos[3], Float:down[3];
        pos[0] = origin[0] + floatcos(angle) * dist;
        pos[1] = origin[1] + floatsin(angle) * dist;
        pos[2] = origin[2];
        down[0] = pos[0]; down[1] = pos[1]; down[2] = pos[2] - 1000.0;
        engfunc(EngFunc_TraceLine, pos, down, IGNORE_MONSTERS, 0, 0);
        get_tr2(0, TR_vecEndPos, endpos);

        new idx = g_ClNext;
        g_ClNext = (g_ClNext + 1) % MAX_CLUSTER;
        g_ClOrigin[idx] = endpos;
        g_ClOwner[idx] = owner;
		g_ClEnt[idx] = 0;

        new Float:delay = 0.5 + 0.3 * float(i);
        set_task(delay, "task_cluster_boom", TASK_CLUSTER + idx);
    }
}

public task_cluster_boom(taskid)
{
    new idx = taskid - TASK_CLUSTER;
    new iorigin[3];
    FVecIVec(g_ClOrigin[idx], iorigin);
    draw_radius(g_ClOrigin[idx], float(g_BlastRadius) * 0.6, g_FxColor[0], g_FxColor[1], g_FxColor[2], 8);
    zpru_fx_sparks(iorigin);
    eff_explode(g_ClOrigin[idx], pev_valid(g_ClEnt[idx]) ? g_ClEnt[idx] : 0, g_ClOwner[idx]);
}

eff_fire(const Float:origin[3])
{
    if (!LibraryExists(LIBRARY_FIRE, LibType_Library)) return;
    new Float:r = eff_radius(EFFECT_FIRE);
    new id;
    for (id = 1; id <= g_MaxPlayers; id++)
        if (in_blast(id, origin, r)) zp_grenade_fire_set(id, 1);
}

eff_frost(const Float:origin[3])
{
    if (!LibraryExists(LIBRARY_FROST, LibType_Library)) return;
    new Float:r = eff_radius(EFFECT_FROST);
    new id;
    for (id = 1; id <= g_MaxPlayers; id++)
        if (in_blast(id, origin, r)) zp_grenade_frost_set(id, 1);
}

eff_push(const Float:origin[3])
{
    new Float:r = eff_radius(EFFECT_PUSH);
    new force = (g_EffectForce[EFFECT_PUSH] > 0) ? g_EffectForce[EFFECT_PUSH] : g_Knockback * 3;
    new id, Float:vorigin[3], Float:vel[3], Float:dir[3], i;
    for (id = 1; id <= g_MaxPlayers; id++)
    {
        if (!in_blast(id, origin, r)) continue;
        pev(id, pev_origin, vorigin);
        for (i = 0; i < 3; i++) dir[i] = vorigin[i] - origin[i];
        new Float:len = floatsqroot(dir[0]*dir[0] + dir[1]*dir[1] + dir[2]*dir[2]);
        if (len < 1.0) continue;
        pev(id, pev_velocity, vel);
        for (i = 0; i < 3; i++) vel[i] += dir[i] / len * float(force);
        vel[2] += float(force) * 0.8;
        set_pev(id, pev_velocity, vel);
        if (g_Shake) zpru_fx_shake(id);
    }
}

eff_poison(const Float:origin[3])
{
    new Float:r = (g_EffectRadius[EFFECT_POISON] > 0.0) ? g_EffectRadius[EFFECT_POISON] : 600.0;
    new Float:dur = (g_EffectDuration[EFFECT_POISON] > 0.0) ? g_EffectDuration[EFFECT_POISON] : 8.0;
    new total = (g_EffectDamage[EFFECT_POISON] > 0) ? g_EffectDamage[EFFECT_POISON] : 40;
    new ticks = floatround(dur, floatround_ceil);
    if (ticks < 1) ticks = 1;
    new per_tick = total / ticks;
    if (per_tick < 1) per_tick = 1;

    new id;
    for (id = 1; id <= g_MaxPlayers; id++)
    {
        if (!in_blast(id, origin, r)) continue;
        g_PoisonActive[id] = true;
        g_PoisonDamage[id] = per_tick;
        g_PoisonTicks[id] = ticks;
        remove_task(id + TASK_POISON);
        set_task(1.0, "task_poison", id + TASK_POISON, _, _, "b");
        new msg[128];
		formatex(msg, charsmax(msg), "%L", id, "ZPRU_MODE_BOMBARDIER_POISON_START");
		client_print(id, print_chat, "%s", msg);
    }
}

public task_poison(taskid)
{
    new id = taskid - TASK_POISON;
    if (!g_PoisonActive[id] || !is_user_alive(id))
    {
        remove_task(taskid);
        g_PoisonActive[id] = false;
        return;
    }
    new health = get_user_health(id);
    new dmg = g_PoisonDamage[id];
    new min_hp = g_EffectMinHp[EFFECT_POISON];
    if (min_hp < 1) min_hp = 1;
    if (health - dmg <= min_hp)
    {
        if (health > min_hp) set_user_health(id, min_hp);
        new msg[128];
		formatex(msg, charsmax(msg), "%L", id, "ZPRU_MODE_BOMBARDIER_POISON_END");
		client_print(id,  print_chat, "%s", msg);
        remove_task(taskid);
        g_PoisonActive[id] = false;
        return;
    }
    set_user_health(id, health - dmg);

    message_begin(MSG_ONE_UNRELIABLE, get_user_msgid("ScreenFade"), _, id);
    write_short(floatround(0.4 * 4096.0));
    write_short(floatround(0.2 * 4096.0));
    write_short(0x0000);
    write_byte(0); write_byte(120); write_byte(0);
    write_byte(80);
    message_end();

    g_PoisonTicks[id]--;
    if (g_PoisonTicks[id] <= 0)
    {
		new msg[128];
		formatex(msg, charsmax(msg), "%L", id, "ZPRU_MODE_BOMBARDIER_POISON_END");
        client_print(id,  print_chat, "%L", id, msg);
        remove_task(taskid);
        g_PoisonActive[id] = false;
    }
}

clear_silence(id)
{
    remove_task(id + TASK_SILENCE);
    g_Silenced[id] = false;
}

clear_poison(id)
{
    remove_task(id + TASK_POISON);
    g_PoisonActive[id] = false;
    g_PoisonDamage[id] = 0;
    g_PoisonTicks[id] = 0;
}

eff_blind(const Float:origin[3])
{
    new Float:r = eff_radius(EFFECT_BLIND);
    new Float:dur = (g_EffectDuration[EFFECT_BLIND] > 0.0) ? g_EffectDuration[EFFECT_BLIND] : 3.0;
    new id, Float:vorigin[3], Float:frac;
    for (id = 1; id <= g_MaxPlayers; id++)
    {
        if (!in_blast(id, origin, r)) continue;
        pev(id, pev_origin, vorigin);
        frac = 1.0 - get_distance_f(origin, vorigin) / r;
        if (frac < 0.3) frac = 0.3;
        message_begin(MSG_ONE_UNRELIABLE, get_user_msgid("ScreenFade"), _, id);
        write_short(floatround(dur * 4096.0));
        write_short(floatround(dur * 4096.0 * 0.7));
        write_short(0x0000);
        write_byte(255); write_byte(255); write_byte(255);
        write_byte(floatround(255.0 * frac));
        message_end();
    }
}

eff_disarm(const Float:origin[3])
{
    new Float:r = eff_radius(EFFECT_DISARM);
    new Float:dur = (g_EffectDuration[EFFECT_DISARM] > 0.0) ? g_EffectDuration[EFFECT_DISARM] : 5.0;
    new id;
    for (id = 1; id <= g_MaxPlayers; id++)
    {
        if (!in_blast(id, origin, r)) continue;
        drop_all_weapons(id);
        g_Silenced[id] = true;
        new msg[128];
		formatex(msg, charsmax(msg), "%L", id, "ZPRU_MODE_BOMBARDIER_SILENCED", floatround(dur));
		client_print(id, print_chat, "%s", msg);
        remove_task(id + TASK_SILENCE);
        set_task(dur, "task_unsilence", id + TASK_SILENCE);
    }
}

stock drop_all_weapons(id)
{
    new weapons[32], count, wname[32];
    get_user_weapons(id, weapons, count);
    for (new j; j < count; j++)
    {
        new w = weapons[j];
        if (w == CSW_KNIFE || w == CSW_C4 || w == 0) continue;
        get_weaponname(w, wname, charsmax(wname));
        engclient_cmd(id, "drop", wname);
    }
}

public task_silence_tick(taskid)
{
    new id = taskid - TASK_SILENCE;
    if (!is_user_alive(id) || !g_Silenced[id])
    {
        remove_task(taskid);
        return;
    }
    new button = pev(id, pev_button);
    if (button & (IN_ATTACK | IN_ATTACK2))
        set_pev(id, pev_button, button & ~(IN_ATTACK | IN_ATTACK2));
}

public task_unsilence(taskid)
{
    new id = taskid - TASK_SILENCE - 500;
    g_Silenced[id] = false;
    remove_task(id + TASK_SILENCE);
}


eff_flare(const Float:origin[3])
{
    new Float:r = (g_EffectRadius[EFFECT_FLARE] > 0.0) ? g_EffectRadius[EFFECT_FLARE] : 255.0;
    new iorigin[3]; FVecIVec(origin, iorigin);
    new id;
    for (id = 1; id <= g_MaxPlayers; id++)
    {
        if (!is_user_connected(id)) continue;
        message_begin(MSG_ONE_UNRELIABLE, SVC_TEMPENTITY, _, id);
        write_byte(TE_DLIGHT);
        write_coord(iorigin[0]); write_coord(iorigin[1]); write_coord(iorigin[2]);
        write_byte(clamp(floatround(r), 1, 255));
        write_byte(g_FxColor[0]); write_byte(g_FxColor[1]); write_byte(g_FxColor[2]);
        write_byte(10); write_byte(2);
        message_end();
    }
}

/* ------------------------------------------------------------- mask */
public task_clear_mask(taskid) { clear_mask(taskid - TASK_MASK); }
clear_mask(id)
{
    remove_task(id + TASK_MASK);
    if (g_MaskType[id] == 0) return;
    new type = g_MaskType[id];
    g_MaskType[id] = 0;
    if (!is_user_connected(id) || !is_user_alive(id)) return;
    if (type == 1)
    {
        if (!flag_get(g_IsBomber, id)) return;
        new model[32];
        ArrayGetString(g_Models, random_num(0, ArraySize(g_Models) - 1), model, charsmax(model));
        cs_set_player_model(id, model);
        if (g_Glow)
            set_user_rendering(id, kRenderFxGlowShell, g_FxColor[0], g_FxColor[1], g_FxColor[2], kRenderNormal, g_GlowAmount);
        else
            set_user_rendering(id);
        remove_task(id + TASK_AURA);
        if (g_Aura) set_task(AURA_INTERVAL, "task_aura", id + TASK_AURA, _, _, "b");
    }
    else if (type == 2)
    {
        if (zp_core_is_zombie(id)) return;
        cs_reset_player_model(id);
    }
}
public fw_CmdStart(id, uc_handle, seed)
{
    if (id < 1 || id > g_MaxPlayers) return FMRES_IGNORED;
    if (!is_user_alive(id)) return FMRES_IGNORED;
    if (!g_Silenced[id]) return FMRES_IGNORED;

    new button = get_uc(uc_handle, UC_Buttons);
    new newbutton = button & ~(IN_ATTACK | IN_ATTACK2);
    if (newbutton != button)
        set_uc(uc_handle, UC_Buttons, newbutton);
    return FMRES_HANDLED;
}


public fw_PlayerPreThink(id)
{
    if (id < 1 || id > g_MaxPlayers) return FMRES_IGNORED;
    if (!is_user_alive(id)) return FMRES_IGNORED;
    if (!g_Silenced[id]) return FMRES_IGNORED;

    new button = pev(id, pev_button);
    if (button & IN_ATTACK)
        set_pev(id, pev_button, button & ~IN_ATTACK);
    if (button & IN_ATTACK2)
        set_pev(id, pev_button, button & ~IN_ATTACK2);
    return FMRES_IGNORED;
}

public fw_TakeDamage(victim, inflictor, attacker, Float:damage, damage_type)
{
    if (attacker < 1 || attacker > g_MaxPlayers) return HAM_IGNORED;
    if (g_Silenced[attacker]) return HAM_SUPERCEDE;
    if (!is_user_alive(victim) || zp_core_is_zombie(victim)) return HAM_IGNORED;
    clear_mask(attacker);
    client_print(attacker, print_chat, "%L", attacker, "ZPRU_MODE_BOMBARDIER_IMIT_OFF");
    return HAM_IGNORED;
}

public fw_TraceAttack(victim, attacker, Float:damage, Float:direction[3], tracehandle, damage_type)
{
    if (attacker < 1 || attacker > g_MaxPlayers) return HAM_IGNORED;
    if (g_Silenced[attacker]) return HAM_SUPERCEDE;
    return HAM_IGNORED;
}


/* ------------------------------------------------------------- status */
public task_status(taskid)
{
    new id = taskid - TASK_STATUS;
    if (!is_user_alive(id)) { remove_task(taskid); return; }

    new bwid = g_CarrierWpn[g_BombCarrierId];
    new bool:bhas = user_has_weapon(id, bwid) ? true : false;
    if (g_HadBomb[id] && !bhas)
        if (g_NextBomb[id] <= get_gametime()) g_NextBomb[id] = get_gametime() + g_BombCooldown;
    g_HadBomb[id] = bhas;
    if (!bhas && get_gametime() >= g_NextBomb[id]) give_bomb(id);

    new bool:phas = false;
    if (g_PsyCarrierId >= 0)
    {
        new pwid = g_CarrierWpn[g_PsyCarrierId];
        phas = user_has_weapon(id, pwid) ? true : false;
        if (g_HadPsy[id] && !phas)
            if (g_NextPsy[id] <= get_gametime()) g_NextPsy[id] = get_gametime() + g_PsyCooldown;
        g_HadPsy[id] = phas;
        if (!phas && get_gametime() >= g_NextPsy[id]) give_psy(id);
    }

    new bool:ihas = false;
    if (g_ImitCarrierId >= 0)
    {
        new iwid = g_CarrierWpn[g_ImitCarrierId];
        ihas = user_has_weapon(id, iwid) ? true : false;
        if (g_HadImit[id] && !ihas)
            if (g_NextImit[id] <= get_gametime()) g_NextImit[id] = get_gametime() + g_ImitCooldown;
        g_HadImit[id] = ihas;
        if (!ihas && get_gametime() >= g_NextImit[id]) give_imit(id);
    }

    zpru_hud_set(ZPRU_ZONE_RIGHT_MIDDLE, ZPRU_COLOR_ZOMBIE, 0.6);

    if (g_MaskType[id] == 1)
    {
        new Float:elapsed = get_gametime() - g_MaskStart[id];
        new Float:remaining = g_ImitDuration - elapsed;
        if (remaining < 0.0) remaining = 0.0;
        new cur2 = get_user_weapon(id);
        new eff_name[48];
        if (cur2 == bwid && g_BombEffect[id] >= 0 && g_BombEffect[id] < EFFECT_COUNT)
            formatex(eff_name, charsmax(eff_name), "%L", id, g_EffectLangKey[g_BombEffect[id]]);
        else if (g_PsyCarrierId >= 0 && cur2 == g_CarrierWpn[g_PsyCarrierId] && g_PsyEffect[id] >= 0 && g_PsyEffect[id] < EFFECT_COUNT)
            formatex(eff_name, charsmax(eff_name), "%L", id, g_EffectLangKey[g_PsyEffect[id]]);
        else
            formatex(eff_name, charsmax(eff_name), "%L", id, "ZPRU_MODE_BOMBARDIER_EFF_NONE");
        show_hudmessage(id, "%L", id, "ZPRU_MODE_BOMBARDIER_STATUS_HIDDEN_WITH", floatround(remaining, floatround_ceil), eff_name);
        return;
    }

    new cur = get_user_weapon(id);
    if (cur == bwid && g_BombEffect[id] >= 0 && g_BombEffect[id] < EFFECT_COUNT)
    {
        new eff_name[48];
        formatex(eff_name, charsmax(eff_name), "%L", id, g_EffectLangKey[g_BombEffect[id]]);
        show_hudmessage(id, "%L", id, "ZPRU_MODE_BOMBARDIER_INHAND_BOMB_NAMED", eff_name);
        return;
    }
    if (g_PsyCarrierId >= 0 && cur == g_CarrierWpn[g_PsyCarrierId] && g_PsyEffect[id] >= 0 && g_PsyEffect[id] < EFFECT_COUNT)
    {
        new eff_name[48];
        formatex(eff_name, charsmax(eff_name), "%L", id, g_EffectLangKey[g_PsyEffect[id]]);
        show_hudmessage(id, "%L", id, "ZPRU_MODE_BOMBARDIER_INHAND_PSY_NAMED", eff_name);
        return;
    }
    if (g_ImitCarrierId >= 0 && cur == g_CarrierWpn[g_ImitCarrierId])
    {
        new eff_name[48];
        new se = (g_SmokeEffect[id] >= 0 && g_SmokeEffect[id] < SMOKE_COUNT) ? g_SmokeEffect[id] : SMOKE_IMITATOR;
        formatex(eff_name, charsmax(eff_name), "%L", id, g_SmokeLangKey[se]);
        show_hudmessage(id, "%L", id, "ZPRU_MODE_BOMBARDIER_INHAND_SMOKE_NAMED", eff_name);
        return;
    }

    new Float:bwait = g_NextBomb[id] - get_gametime();
    new Float:pwait = (g_PsyCarrierId >= 0) ? (g_NextPsy[id] - get_gametime()) : 0.0;
    new Float:iwait = (g_ImitCarrierId >= 0) ? (g_NextImit[id] - get_gametime()) : 0.0;
    if (bwait < 0.0) bwait = 0.0;
    if (pwait < 0.0) pwait = 0.0;
    if (iwait < 0.0) iwait = 0.0;
    if (bwait > 0.0 || pwait > 0.0 || iwait > 0.0)
        show_hudmessage(id, "%L", id, "ZPRU_MODE_BOMBARDIER_STATUS_BOTH",
            floatround(bwait, floatround_ceil), floatround(pwait, floatround_ceil), floatround(iwait, floatround_ceil));
    else
        show_hudmessage(id, "%L", id, "ZPRU_MODE_BOMBARDIER_STATUS_READY");
}

/* ------------------------------------------------------------- death */
public fw_Killed(victim, attacker, shouldgib)
{
    clear_mask(victim);
    clear_poison(victim);
    clear_silence(victim);
    if (!flag_get(g_IsBomber, victim)) return HAM_IGNORED;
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
        zpru_mode_notice("ZPRU_MODE_BOMBARDIER_NOTICE", name, ZPRU_COLOR_ZOMBIE);
    }
}

/* ------------------------------------------------------------- test */
yesno(id, bool:value, out[], len)
{
    if (value) formatex(out, len, "%L", id, "ZPRU_MODE_BOMBARDIER_YES");
    else       formatex(out, len, "%L", id, "ZPRU_MODE_BOMBARDIER_NO");
}
public cmd_test(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED;
    new arg[16]; read_argv(1, arg, charsmax(arg));
    if (equali(arg, "start"))
    {
        if (g_ModeId < 0) console_print(id, "%L", id, "ZPRU_MODE_BOMBARDIER_T_NOREG");
        else if (zp_gamemodes_get_current() != ZP_NO_GAME_MODE) console_print(id, "%L", id, "ZPRU_MODE_BOMBARDIER_T_BUSY");
        else { console_print(id, "%L", id, "ZPRU_MODE_BOMBARDIER_T_STARTING"); zp_gamemodes_start(g_ModeId); }
        return PLUGIN_HANDLED;
    }
    new yn[24], i, bosses, he_n, psy_n, sm_n;
    for (i = 1; i <= g_MaxPlayers; i++) if (flag_get(g_IsBomber, i)) bosses++;
    for (i = HE_EFF_FIRST; i <= HE_EFF_LAST; i++)   if (g_EffectEnabled[i] && g_EffectWeight[i] > 0) he_n++;
    for (i = PSY_EFF_FIRST; i <= PSY_EFF_LAST; i++) if (g_EffectEnabled[i] && g_EffectWeight[i] > 0) psy_n++;
    if (g_ImitEnabled) sm_n++;
    if (g_TeleportEnabled) sm_n++;

    console_print(id, "%L", id, "ZPRU_MODE_BOMBARDIER_T_HEADER", ZPRU_VERSION_STR);
    yesno(id, g_CfgOk, yn, charsmax(yn));
    console_print(id, "%L", id, "ZPRU_MODE_BOMBARDIER_T_JSON", yn);
    console_print(id, "%L", id, "ZPRU_MODE_BOMBARDIER_T_MODE", g_ZpName, g_ModeId, g_Chance, g_MinPlayers);
    console_print(id, "%L", id, "ZPRU_MODE_BOMBARDIER_T_CURRENT", zp_gamemodes_get_current());
    yesno(id, bool:(g_Sprite != 0), yn, charsmax(yn));
    console_print(id, "%L", id, "ZPRU_MODE_BOMBARDIER_T_SPRITE", g_SpriteName, yn);
    console_print(id, "%L", id, "ZPRU_MODE_BOMBARDIER_T_LISTS", ArraySize(g_Models), ArraySize(g_Sounds));
    console_print(id, "%L", id, "ZPRU_MODE_BOMBARDIER_T_BOMB", g_BombFuse, g_BombCooldown, g_KillRadius, g_BlastRadius, g_BlastDamage);
    console_print(id, "%L", id, "ZPRU_MODE_BOMBARDIER_T_BOSSES", bosses);
    console_print(id, "%L", id, "ZPRU_MODE_BOMBARDIER_T_EFFECTS", he_n, psy_n, sm_n, ArraySize(g_HumanModels), ArraySize(g_ZombieModels));
    console_print(id, "%L", id, "ZPRU_MODE_BOMBARDIER_T_HELP");
    return PLUGIN_HANDLED;
}