/*
 * ZPRU Mode Vote v1.4
 * Changelog:
 *   v1.1 - vote_time 15 -> 8 s (fits inside ZP's ~10.2 s gamemode window)
 *          "random won" now really picks a random installed mode
 *          try_apply keeps g_Pending on failure and retries next round
 *   v1.2 - MAX_PICK 7 -> MAX_MODES (32), MAX_OPT 8 -> 33
 *          options clamp 7 -> MAX_MODES, menu pagination
 *   v1.3 - MPROP_PERPAGE 8 -> 7 (8 rejected: "Cannot set 8 items per page")
 *          vote menu re-opens every 2 s for non-voters
 *          vote finishes immediately when all connected humans voted
 *          g_VoteMenu[33] tracked, old menus destroyed before re-creation
 *   v1.4 - g_MenuPage[33] stores current page (MENU_MORE / MENU_BACK tracked)
 *          reopen restores the same page, so shop / class menus do not reset the list
 *          REOPEN_IDLE 4 s: no menu activity -> recreate (covers shop replacing our menu)
 * Config : configs/zpru_custom/modevote.json
 * Lang   : data/lang/zpru_custom/zpru_modevote.txt
 * Test   : zpru_test_modevote
 * Load   : after zpru_core and zp50_gamemodes
 */
#include <amxmodx>
#include <amxmisc>
#include <zp50_gamemodes>
#include <zpru>

#define PLUGIN_ID      "modevote"
#define TASK_FINISH    100
#define TASK_AUTOVOTE  200
#define TASK_APPLY     300
#define TASK_REOPEN    400

#define MAX_MODES      32
#define MAX_PICK       MAX_MODES
#define MAX_OPT        (MAX_MODES + 1)

#define REOPEN_INTERVAL  1.5

new const g_DefId[][] = { "sniper", "assassin", "nightcrawler", "plasma", "dragon", "knifer", "wesker", "spy", "bombardier" };
new const g_DefZp[][] = { "Sniper Mode", "Assassin Mode", "NightCrawler Mode", "Plasma Mode", "Dragon Mode", "Knifer Mode", "Wesker Mode", "Spy Mode", "Bombardier Mode" };

new g_Every = 5, g_MinPlayers = 2, g_Options = 5;
new Float:g_VoteTime = 8.0, Float:g_EndDelay = 1.0, Float:g_ApplyDelay = 1.0;
new bool:g_AllowRandom = true, bool:g_SkipLast = true;
new bool:g_CfgOk;
new Array:g_ModeId, Array:g_ModeZp;

new g_MaxPlayers, g_Access;
new bool:g_Voting, bool:g_EndShown;
new g_OptMode[MAX_OPT], g_Votes[MAX_OPT], g_OptCount;
new g_Voted;
new g_Pending = -1, g_PendingIdx = -1, g_LastIdx = -1;
new g_Rounds;
new g_VoteMenu[33];
new g_MenuPage[33];
new Float:g_MenuOpenTime[33];

public plugin_init()
{
    register_plugin("ZPRU Mode Vote", ZPRU_VERSION_STR, "ZPRU");
    zpru_register_lang(PLUGIN_ID);
    g_MaxPlayers = get_maxplayers();
    g_ModeId = ArrayCreate(32);
    g_ModeZp = ArrayCreate(32);
    load_config();

    g_Access = zpru_test_access();
    register_concmd("zpru_vote_start",  "cmd_start",  g_Access, "ZPRU_MODEVOTE_CMD_START",  -1, true);
    register_concmd("zpru_vote_cancel", "cmd_cancel", g_Access, "ZPRU_MODEVOTE_CMD_CANCEL", -1, true);

    register_event("HLTV", "ev_new_round", "a", "1=0", "2=0");
    register_logevent("ev_round_end", 2, "1=Round_End");

    zpru_register_test_cmd(PLUGIN_ID, "cmd_test");
}

load_config()
{
    new JSON:j = zpru_cfg_load(PLUGIN_ID);
    if (j != Invalid_JSON && json_is_object(j))
    {
        g_CfgOk = true;
        zpru_cfg_int(j, "every_rounds", g_Every);
        zpru_cfg_int(j, "min_players", g_MinPlayers);
        zpru_cfg_int(j, "options", g_Options);
        zpru_cfg_float(j, "vote_time", g_VoteTime);
        zpru_cfg_float(j, "round_end_delay", g_EndDelay);
        zpru_cfg_float(j, "apply_delay", g_ApplyDelay);
        zpru_cfg_bool(j, "allow_random", g_AllowRandom);
        zpru_cfg_bool(j, "skip_last_winner", g_SkipLast);

        if (json_object_has_value(j, "modes", JSONArray))
        {
            new JSON:arr = json_object_get_value(j, "modes");
            new i, n = json_array_get_count(arr), id[32], zp[32], bool:enabled;
            for (i = 0; i < n && ArraySize(g_ModeId) < MAX_MODES; i++)
            {
                new JSON:o = json_array_get_value(arr, i);
                if (o == Invalid_JSON) continue;
                id[0] = 0; zp[0] = 0; enabled = true;
                zpru_cfg_str(o, "id", id, charsmax(id));
                zpru_cfg_str(o, "zp_name", zp, charsmax(zp));
                zpru_cfg_bool(o, "enabled", enabled);
                if (enabled && id[0] && zp[0])
                {
                    ArrayPushString(g_ModeId, id);
                    ArrayPushString(g_ModeZp, zp);
                }
                json_free(o);
            }
            json_free(arr);
        }
    }
    else
        log_amx("%L", LANG_SERVER, "ZPRU_MODEVOTE_LOG_NOCONF", "modevote.json");
    if (j != Invalid_JSON) json_free(j);

    if (!ArraySize(g_ModeId))
    {
        new i;
        for (i = 0; i < sizeof g_DefId; i++)
        {
            ArrayPushString(g_ModeId, g_DefId[i]);
            ArrayPushString(g_ModeZp, g_DefZp[i]);
        }
    }

    g_Every = max(g_Every, 0);
    g_MinPlayers = max(g_MinPlayers, 1);
    g_Options = clamp(g_Options, 2, MAX_MODES);
    if (g_VoteTime < 5.0)  g_VoteTime  = 5.0;
    if (g_EndDelay < 0.5)  g_EndDelay  = 0.5;
    if (g_ApplyDelay < 0.5) g_ApplyDelay = 0.5;
}

zp_id_of(idx)
{
    new zp[32];
    ArrayGetString(g_ModeZp, idx, zp, charsmax(zp));
    return zp_gamemodes_get_id(zp);
}

mode_label(id, idx, out[], len)
{
    new mid[32], key[64];
    ArrayGetString(g_ModeId, idx, mid, charsmax(mid));
    strtoupper(mid);
    formatex(key, charsmax(key), "ZPRU_MODEVOTE_NAME_%s", mid);
    if (GetLangTransKey(key) != TransKey_Bad)
        formatex(out, len, "%L", id, key);
    else
        ArrayGetString(g_ModeZp, idx, out, len);
}

humans_count()
{
    new n, id;
    for (id = 1; id <= g_MaxPlayers; id++)
        if (is_user_connected(id) && !is_user_bot(id) && !is_user_hltv(id))
            n++;
    return n;
}

bool:all_voted()
{
    for (new i = 1; i <= g_MaxPlayers; i++)
    {
        if (!is_user_connected(i) || is_user_bot(i) || is_user_hltv(i)) continue;
        if (!(g_Voted & (1 << (i & 31)))) return false;
    }
    return true;
}

bool:start_vote(bool:forced)
{
    if (g_Voting) return false;
    if (!forced && humans_count() < g_MinPlayers) return false;

    new cand[MAX_MODES], n, i;
    for (i = 0; i < ArraySize(g_ModeId); i++)
        if (zp_id_of(i) != ZP_INVALID_GAME_MODE)
            cand[n++] = i;
    if (g_SkipLast && g_LastIdx >= 0 && n > g_Options)
    {
        for (i = 0; i < n; i++)
            if (cand[i] == g_LastIdx) { cand[i] = cand[--n]; break; }
    }
    new take = min(n, g_Options);
    if (take < 2) return false;

    new r, tmp;
    for (i = 0; i < take; i++)
    {
        r = random_num(i, n - 1);
        tmp = cand[i]; cand[i] = cand[r]; cand[r] = tmp;
        g_OptMode[i] = cand[i];
    }
    g_OptCount = take;
    if (g_AllowRandom) g_OptMode[g_OptCount++] = -1;

    arrayset(g_Votes, 0, sizeof g_Votes);
    g_Voted = 0;
    for (i = 0; i < 33; i++)
    {
        g_VoteMenu[i] = 0;
        g_MenuPage[i] = 0;
    }
    g_Voting = true;

    set_task(g_VoteTime, "task_finish", TASK_FINISH);
    set_task(REOPEN_INTERVAL, "task_reopen", TASK_REOPEN, _, _, "b");

    zpru_hud_set(ZPRU_ZONE_SUMMARY, ZPRU_COLOR_REWARD, 5.0, 1);
    for (i = 1; i <= g_MaxPlayers; i++)
    {
        if (!is_user_connected(i) || is_user_bot(i)) continue;
        show_hudmessage(i, "%L", i, "ZPRU_MODEVOTE_ANNOUNCE", floatround(g_VoteTime));
        open_menu(i);
    }
    return true;
}

open_menu(id)
{
    if (g_VoteMenu[id] > 0)
    {
        menu_destroy(g_VoteMenu[id]);
        g_VoteMenu[id] = 0;
    }

    new title[64], label[64], o;
    formatex(title, charsmax(title), "\y%L", id, "ZPRU_MODEVOTE_TITLE");
    new menu = menu_create(title, "vote_handler");
    for (o = 0; o < g_OptCount; o++)
    {
        if (g_OptMode[o] >= 0)
            mode_label(id, g_OptMode[o], label, charsmax(label));
        else
            formatex(label, charsmax(label), "\d%L", id, "ZPRU_MODEVOTE_RANDOM");
        menu_additem(menu, label);
    }
    menu_setprop(menu, MPROP_EXIT, MEXIT_NEVER);
    menu_setprop(menu, MPROP_PERPAGE, 7);
    menu_display(id, menu, g_MenuPage[id]);
    g_VoteMenu[id] = menu;
    g_MenuOpenTime[id] = get_gametime();
}

public vote_handler(id, menu, item)
{
    if (item == MENU_MORE)
    {
        g_MenuPage[id]++;
        g_MenuOpenTime[id] = get_gametime();
        return PLUGIN_HANDLED;
    }
    if (item == MENU_BACK)
    {
        if (g_MenuPage[id] > 0) g_MenuPage[id]--;
        g_MenuOpenTime[id] = get_gametime();
        return PLUGIN_HANDLED;
    }
    /* ESC, timeout, shop replaced our menu -> mark it as closed */
    if (item < 0 || item >= g_OptCount)
    {
        g_VoteMenu[id] = 0;
        return PLUGIN_HANDLED;
    }

    /* real vote */
    g_VoteMenu[id] = 0;
    menu_destroy(menu);
    if (!g_Voting) return PLUGIN_HANDLED;

    new bit = 1 << (id & 31);
    if (g_Voted & bit) return PLUGIN_HANDLED;
    g_Voted |= bit;
    g_Votes[item]++;

    new label[64];
    if (g_OptMode[item] >= 0) mode_label(id, g_OptMode[item], label, charsmax(label));
    else formatex(label, charsmax(label), "%L", id, "ZPRU_MODEVOTE_RANDOM");
    client_print(id, print_chat, "%L", id, "ZPRU_MODEVOTE_VOTED", label);

    if (g_Voting && all_voted())
    {
        remove_task(TASK_FINISH);
        task_finish();
    }
    return PLUGIN_HANDLED;
}

public task_reopen()
{
    if (!g_Voting)
    {
        remove_task(TASK_REOPEN);
        return;
    }
    for (new i = 1; i <= g_MaxPlayers; i++)
    {
        if (!is_user_connected(i) || is_user_bot(i)) continue;
        if (g_Voted & (1 << (i & 31))) continue;
        if (g_VoteMenu[i] > 0) continue;   /* menu open -> leave alone */
        open_menu(i);                       /* closed/replaced -> recreate now */
    }
}
public task_finish()
{
    if (!g_Voting) return;
    g_Voting = false;
    remove_task(TASK_REOPEN);

    for (new i = 1; i <= g_MaxPlayers; i++)
    {
        if (g_VoteMenu[i] > 0)
        {
            menu_destroy(g_VoteMenu[i]);
            g_VoteMenu[i] = 0;
        }
        g_MenuPage[i] = 0;
    }

    new o, best, total;
    for (o = 0; o < g_OptCount; o++)
    {
        total += g_Votes[o];
        best = max(best, g_Votes[o]);
    }
    if (total < 1)
    {
        announce("ZPRU_MODEVOTE_NO_VOTES", -1, 0);
        return;
    }

    new tied[MAX_OPT], count;
    for (o = 0; o < g_OptCount; o++)
        if (g_Votes[o] == best) tied[count++] = o;
    new win = tied[random_num(0, count - 1)];

    if (g_OptMode[win] < 0)
    {
        new real_opts[MAX_OPT], rc;
        for (o = 0; o < g_OptCount; o++)
            if (g_OptMode[o] >= 0) real_opts[rc++] = o;
        if (rc < 1) { announce("ZPRU_MODEVOTE_NO_VOTES", -1, 0); return; }
        win = real_opts[random_num(0, rc - 1)];
    }

    g_PendingIdx = g_OptMode[win];
    g_LastIdx = g_PendingIdx;
    g_Pending = zp_id_of(g_PendingIdx);
    announce("ZPRU_MODEVOTE_WINNER", g_PendingIdx, best);
    try_apply();
}

announce(const key[], idx, votes)
{
    new i, label[64];
    zpru_hud_set(ZPRU_ZONE_SUMMARY, ZPRU_COLOR_REWARD, 6.0, 1);
    for (i = 1; i <= g_MaxPlayers; i++)
    {
        if (!is_user_connected(i) || is_user_bot(i)) continue;
        if (idx >= 0)
        {
            mode_label(i, idx, label, charsmax(label));
            show_hudmessage(i, "%L", i, key, label, votes);
        }
        else
            show_hudmessage(i, "%L", i, key, votes);
    }
}

try_apply()
{
    if (g_Pending < 0 || g_Pending == ZP_INVALID_GAME_MODE) return;
    if (zp_gamemodes_get_current() != ZP_NO_GAME_MODE) return;
    if (zpru_alive_count() < g_MinPlayers) return;

    new mode = g_Pending;
    if (zp_gamemodes_start(mode))
        g_Pending = -1;
}

public ev_new_round()
{
    g_Rounds++;
    g_EndShown = false;
    remove_task(TASK_APPLY);
    set_task(g_ApplyDelay, "task_apply", TASK_APPLY);
}

public task_apply()
{
    try_apply();
}

public ev_round_end()
{
    if (g_EndShown) return;
    g_EndShown = true;
    if (g_Every > 0 && g_Rounds > 0 && (g_Rounds % g_Every) == 0 && !g_Voting)
        set_task(g_EndDelay, "task_autovote", TASK_AUTOVOTE);
}

public task_autovote()
{
    start_vote(false);
}

public cmd_start(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED;
    if (start_vote(true)) console_print(id, "%L", id, "ZPRU_MODEVOTE_STARTED");
    else console_print(id, "%L", id, "ZPRU_MODEVOTE_CANT");
    return PLUGIN_HANDLED;
}

public cmd_cancel(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED;
    if (!g_Voting)
    {
        console_print(id, "%L", id, "ZPRU_MODEVOTE_NOT_RUNNING");
        return PLUGIN_HANDLED;
    }
    remove_task(TASK_FINISH);
    remove_task(TASK_REOPEN);
    g_Voting = false;
    new i;
    for (i = 1; i <= g_MaxPlayers; i++)
    {
        if (is_user_connected(i) && !is_user_bot(i))
            menu_cancel(i);
        if (g_VoteMenu[i] > 0)
        {
            menu_destroy(g_VoteMenu[i]);
            g_VoteMenu[i] = 0;
        }
        g_MenuPage[i] = 0;
    }
    console_print(id, "%L", id, "ZPRU_MODEVOTE_CANCELLED");
    return PLUGIN_HANDLED;
}

yesno(id, bool:value, out[], len)
{
    if (value) formatex(out, len, "%L", id, "ZPRU_MODEVOTE_YES");
    else formatex(out, len, "%L", id, "ZPRU_MODEVOTE_NO");
}

public cmd_test(id, level, cid)
{
    if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED;

    new yn[24], mid[32], zp[32], i, zid, valid;
    console_print(id, "%L", id, "ZPRU_MODEVOTE_T_HEADER", ZPRU_VERSION_STR);
    yesno(id, g_CfgOk, yn, charsmax(yn));
    console_print(id, "%L", id, "ZPRU_MODEVOTE_T_JSON", yn);
    console_print(id, "%L", id, "ZPRU_MODEVOTE_T_RULES", g_Every, g_MinPlayers, g_Options, g_VoteTime);
    yesno(id, g_Voting, yn, charsmax(yn));
    console_print(id, "%L", id, "ZPRU_MODEVOTE_T_STATE", g_Rounds, yn, g_Pending);

    for (i = 0; i < ArraySize(g_ModeId); i++)
    {
        ArrayGetString(g_ModeId, i, mid, charsmax(mid));
        ArrayGetString(g_ModeZp, i, zp, charsmax(zp));
        zid = zp_gamemodes_get_id(zp);
        if (zid != ZP_INVALID_GAME_MODE) valid++;
        console_print(id, "%L", id, "ZPRU_MODEVOTE_T_MODE", mid, zp, zid);
    }
    console_print(id, "%L", id, "ZPRU_MODEVOTE_T_VALID", valid, ArraySize(g_ModeId));
    console_print(id, "%L", id, "ZPRU_MODEVOTE_T_HELP");
    return PLUGIN_HANDLED;
}