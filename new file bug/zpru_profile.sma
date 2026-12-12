/*================================================================================
	[ZPRU] «Профиль»: уровни, титулы, префиксы в чате, HUD и хаб-меню
	--------------------------------------------------------------------
	* ОПЫТ (XP): убил зомби +10, убил человека (за зомби) +10, заразил +8,
	  пережил раунд человеком +20. Повышение уровня даёт награду.
	* УРОВНИ 1..40, формула: опыт до уровня L = (L-1)*100 + 30*(L-1)*L
	* ТИТУЛЫ меняются по мере роста (см. таблицу ниже).
	* ПРЕФИКСЫ ПРИВИЛЕГИЙ в чате (метки доступа в users.ini):
	    m  ->  [Мародёр]     (платная лёгкая привилегия)
	    n  ->  [Комендант]   (модератор: безопасные админ-права)
	    o  ->  [Пепельный князь] (платная старшая привилегия)
	  Названия можно поменять кварами/константами ниже.
	* /menu - хаб: Лавка, Рынок, Подарок, Салют, Классы, Профиль
	* /rank - показать свой уровень (рейтинг /top появится в SQL-версии)
	Данные хранятся в nvault (MySQL не нужен).
================================================================================*/

#include <amxmodx>
#include <amxmisc>
#include <fun>
#include <cstrike>
#include <nvault>
#include <hamsandwich>
#include <cs_ham_bots_api>
#include <zp50_core>
#include <zp50_gamemodes>
#include <zp50_ammopacks>
#include <zp50_class_zombie>
#include <zp50_items>

#define PLUGIN_NAME		"[ZPRU] Profile: Levels + Prefixes + HUD"
#define PLUGIN_VER		"1.0"

#define MAX_LEVEL		40
#define TASK_BONUS		8200
#define TASK_HUD		8100

new const g_Titles[][] = {
	"Салага",
	"Новобранец",
	"Бродяга",
	"Беспризорник",
	"Оборванец",
	"Выживший",
	"Скиталец",
	"Мародёр-новичок",
	"Следопыт",
	"Добытчик",
	"Охотник",
	"Егерь",
	"Сталкер",
	"Стрелок",
	"Часовой",
	"Караульный",
	"Ветеран",
	"Рейнджер",
	"Боец",
	"Головорез",
	"Страж пустоши",
	"Страж руин",
	"Гроза крыс",
	"Гроза гнили",
	"Гроза упырей",
	"Костолом",
	"Крушитель",
	"Пепельный воин",
	"Сержант",
	"Лейтенант",
	"Капитан",
	"Майор",
	"Полковник",
	"Ночной дозор",
	"Хозяин ночи",
	"Ужас упырей",
	"Повелитель руин",
	"Серый кардинал",
	"Лорд пустоши",
	"Последний рубеж"
}

new g_Vault
new g_XP[33], g_Level[33]
new bool:g_Loaded[33]
new g_HudSync, g_MaxPlayers
new cvar_xp_kill, cvar_xp_infect, cvar_xp_survive, cvar_mult_m, cvar_mult_o
new cvar_tag_m, cvar_tag_n, cvar_tag_o, cvar_lvl_hp, cvar_lvl_hp_cap, cvar_lvl_zhp

public plugin_init()
{
	register_plugin(PLUGIN_NAME, PLUGIN_VER, "ZPRU")

	cvar_xp_kill    = register_cvar("zpru_xp_kill", "10")
	cvar_xp_infect  = register_cvar("zpru_xp_infect", "8")
	cvar_xp_survive = register_cvar("zpru_xp_survive", "20")
	cvar_mult_m     = register_cvar("zpru_xp_mult_m", "1.10")
	cvar_mult_o     = register_cvar("zpru_xp_mult_o", "1.25")
	cvar_lvl_hp     = register_cvar("zpru_level_hp", "1")        // +HP людям за каждый уровень
	cvar_lvl_hp_cap = register_cvar("zpru_level_hp_cap", "40")   // потолок бонуса HP людей
	cvar_lvl_zhp    = register_cvar("zpru_level_zombie_hp", "15") // +HP зомби за каждый уровень
	cvar_tag_m      = register_cvar("zpru_tag_m", "Мародёр")
	cvar_tag_n      = register_cvar("zpru_tag_n", "Комендант")
	cvar_tag_o      = register_cvar("zpru_tag_o", "Пепельный князь")

	register_clcmd("say", "hook_say")
	register_clcmd("say_team", "hook_say_team")
	register_concmd("zpru_xp", "cmd_xp_srv", ADMIN_RCON, "<#userid> <xp>")
	register_clcmd("zpru_more", "cmd_menu")               // клавиша 8 в меню на M
	register_clcmd("say /menu", "cmd_menu")
	register_clcmd("say /rank", "cmd_rank")
	RegisterHam(Ham_Killed, "player", "fw_Killed_Post", 1)
	RegisterHamBots(Ham_Killed, "fw_Killed_Post", 1)

	g_Vault = nvault_open("zpru_profile")
	g_MaxPlayers = get_maxplayers()
	g_HudSync = CreateHudSyncObj()

	set_task(1.0, "task_hud", TASK_HUD, _, _, "b")
}

public plugin_end()
{
	if (g_Vault != INVALID_HANDLE)
		nvault_close(g_Vault)
}

/*================ Уровни ================*/
XpForLevel(lvl)
{
	if (lvl <= 1) return 0
	return (lvl - 1) * 100 + 30 * (lvl - 1) * lvl
}

LevelFromXp(xp)
{
	new lvl = 1
	while (lvl < MAX_LEVEL && xp >= XpForLevel(lvl + 1))
		lvl++
	return lvl
}

GetTitle(lvl, out[], len)
{
	new idx = lvl - 1
	if (idx < 0) idx = 0
	if (idx >= sizeof g_Titles) idx = sizeof g_Titles - 1
	copy(out, len, g_Titles[idx])
}

/*================ nvault ================*/
GetKey(id, key[], len)
{
	new auth[34]
	get_user_authid(id, auth, charsmax(auth))
	if (containi(auth, "LAN") != -1 || containi(auth, "PENDING") != -1 || !auth[0])
	{
		new name[32]
		get_user_name(id, name, charsmax(name))
		formatex(key, len, "N_%s", name)
	}
	else
		copy(key, len, auth)
}

public client_putinserver(id)
{
	g_XP[id] = 0
	g_Level[id] = 1
	g_Loaded[id] = false
	if (is_user_bot(id) || is_user_hltv(id))
		return
	new key[40], data[16]
	GetKey(id, key, charsmax(key))
	if (nvault_get(g_Vault, key, data, charsmax(data)))
		g_XP[id] = str_to_num(data)
	g_Level[id] = LevelFromXp(g_XP[id])
	g_Loaded[id] = true
}

SaveData(id)
{
	if (!g_Loaded[id]) return
	new key[40], data[16]
	GetKey(id, key, charsmax(key))
	num_to_str(g_XP[id], data, charsmax(data))
	nvault_set(g_Vault, key, data)
}

public client_disconnected(id)
{
	SaveData(id)
	g_Loaded[id] = false
	g_XP[id] = 0
	g_Level[id] = 1
}

/*================ Начисление опыта ================*/
AddXp(id, base)
{
	if (!g_Loaded[id] || base <= 0) return
	new Float:mult = 1.0
	new flags = get_user_flags(id)
	if (flags & ADMIN_LEVEL_C)
		mult = get_pcvar_float(cvar_mult_o)
	else if (flags & ADMIN_LEVEL_A)
		mult = get_pcvar_float(cvar_mult_m)
	g_XP[id] += floatround(base * mult)

	new newlvl = LevelFromXp(g_XP[id])
	if (newlvl > g_Level[id])
	{
		new name[48], title[64]
		get_user_name(id, name, charsmax(name))
		while (g_Level[id] < newlvl)
		{
			g_Level[id]++
			// Награда за уровень: аммо и деньги
			zp_ammopacks_set(id, zp_ammopacks_get(id) + 4 + g_Level[id] / 5)
			cs_set_user_money(id, min(cs_get_user_money(id) + 300, 16000))
		}
		GetTitle(g_Level[id], title, charsmax(title))
		client_print(0, print_chat, "[Уровень] %s достиг %d уровня (%s)!", name, g_Level[id], title)
		client_print(id, print_chat, "[Уровень] Награда за уровень: аммо и $300. Так держать!")
		emit_sound(id, CHAN_AUTO, "ambience/chimes.wav", 0.7, ATTN_NORM, 0, PITCH_NORM)
		SaveData(id)
	}
}

// Бонус уровня: люди получают +HP за уровень (потолок), на 10/20/30 уровне +10 брони; зомби - больше HP
public zp_fw_core_cure_post(id, attacker)
{
	remove_task(id + TASK_BONUS)
	set_task(0.9, "task_bonus", id + TASK_BONUS)
}

public task_bonus(taskid)
{
	new id = taskid - TASK_BONUS
	if (!is_user_alive(id) || !g_Loaded[id])
		return
	new lvl = g_Level[id]
	if (zp_core_is_zombie(id))
	{
		set_user_health(id, get_user_health(id) + (lvl - 1) * get_pcvar_num(cvar_lvl_zhp))
		return
	}
	new bonus = min((lvl - 1) * get_pcvar_num(cvar_lvl_hp), get_pcvar_num(cvar_lvl_hp_cap))
	if (bonus > 0)
		set_user_health(id, get_user_health(id) + bonus)
	new arm = (lvl >= 30) ? 30 : ((lvl >= 20) ? 20 : ((lvl >= 10) ? 10 : 0))
	if (arm > 0)
		cs_set_user_armor(id, min(get_user_armor(id) + arm, 100), CS_ARMOR_KEVLAR)
	if (lvl > 1)
		client_print(id, print_chat, "[Ранг] Бонус уровня %d: +%d HP%s", lvl, bonus, arm > 0 ? ", +броня" : "")
}

public zp_fw_core_infect_post(id, attacker)
{
	remove_task(id + TASK_BONUS)
	set_task(0.9, "task_bonus", id + TASK_BONUS)
	if (is_user_connected(attacker) && attacker != id && zp_core_is_zombie(attacker))
		AddXp(attacker, get_pcvar_num(cvar_xp_infect))
}

public fw_Killed_Post(victim, killer, shouldgib)
{
	if (killer == victim || !is_user_connected(killer))
		return
	// Опыт только за убийство врага (союзников в ZP не бывает)
	if (zp_core_is_zombie(killer) != zp_core_is_zombie(victim))
		AddXp(killer, get_pcvar_num(cvar_xp_kill))
}

public zp_fw_gamemodes_end()
{
	// Пережившие раунд люди получают опыт
	for (new id = 1; id <= g_MaxPlayers; id++)
		if (is_user_alive(id) && !zp_core_is_zombie(id))
			AddXp(id, get_pcvar_num(cvar_xp_survive))
}

/*================ HUD ================*/
// ZP уже показывает внизу слева: HP, класс, аммо (Кредиты). CS показывает $ справа внизу.
// Поэтому наш HUD - только УРОВЕНЬ и ОПЫТ, слева-сверху под радаром, мягкого цвета (без наложения).
public task_hud()
{
	new title[64], need, r, g, b
	for (new id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_connected(id) || is_user_bot(id))
			continue
		GetTitle(g_Level[id], title, charsmax(title))
		need = (g_Level[id] >= MAX_LEVEL) ? g_XP[id] : XpForLevel(g_Level[id] + 1)
		if (is_user_alive(id) && zp_core_is_zombie(id)) { r = 230; g = 160; b = 100; }   // зомби: тёплый янтарь
		else                                             { r = 150; g = 210; b = 230; }   // люди: холодный голубой
		set_hudmessage(r, g, b, 0.01, 0.30, 0, 0.0, 1.1, 0.0, 0.0, -1)
		ShowSyncHudMsg(id, g_HudSync, "[Ур.%d] %s^nXP %d / %d", g_Level[id], title, g_XP[id], need)
	}
}

public cmd_rank(id)
{
	new title[64]
	GetTitle(g_Level[id], title, charsmax(title))
	client_print(id, print_chat, "[Профиль] Уровень %d (%s), опыт %d. До следующего: %d",
		g_Level[id], title, g_XP[id], max(0, XpForLevel(g_Level[id] + 1) - g_XP[id]))
	return PLUGIN_HANDLED
}

/*================ Чат с префиксами ================*/
GetTierTag(id, tag[], len)
{
	new flags = get_user_flags(id)
	tag[0] = 0
	if (flags & ADMIN_LEVEL_C)
		get_pcvar_string(cvar_tag_o, tag, len)
	else if (flags & ADMIN_LEVEL_B)
		get_pcvar_string(cvar_tag_n, tag, len)
	else if (flags & ADMIN_LEVEL_A)
		get_pcvar_string(cvar_tag_m, tag, len)
}

public hook_say(id)
{
	return ProcessChat(id, false)
}

public hook_say_team(id)
{
	return ProcessChat(id, true)
}

ProcessChat(id, bool:teamchat)
{
	static msg[160]
	read_args(msg, charsmax(msg))
	remove_quotes(msg)
	trim(msg)
	// Команды и пустые сообщения не трогаем (другие плагины их обработают)
	if (!msg[0] || msg[0] == '/' || msg[0] == '!' || msg[0] == '.' || msg[0] == '@')
		return PLUGIN_CONTINUE

	static name[48], tag[64], title[64], line[300]
	get_user_name(id, name, charsmax(name))
	GetTierTag(id, tag, charsmax(tag))
	GetTitle(g_Level[id], title, charsmax(title))

	new bool:alive = bool:is_user_alive(id)
	new CsTeams:myteam = cs_get_user_team(id)

	// Собираем строку: [*МЁРТВ*] [Тег] [Ур.N Титул] Ник: сообщение
	line[0] = 0
	if (!alive) add(line, charsmax(line), "^1*МЁРТВ* ")
	if (teamchat) add(line, charsmax(line), "^1(Команда) ")
	if (tag[0])
	{
		add(line, charsmax(line), "^4[")
		add(line, charsmax(line), tag)
		add(line, charsmax(line), "] ")
	}
	new lv[24]
	formatex(lv, charsmax(lv), "^1[Ур.%d] ", g_Level[id])
	add(line, charsmax(line), lv)
	add(line, charsmax(line), "^3")
	add(line, charsmax(line), name)
	add(line, charsmax(line), "^1: ")
	add(line, charsmax(line), msg)

	for (new r = 1; r <= g_MaxPlayers; r++)
	{
		if (!is_user_connected(r))
			continue
		// Живые не видят чат мёртвых и наоборот (как в обычной CS)
		if (alive != bool:is_user_alive(r))
			continue
		if (teamchat && cs_get_user_team(r) != myteam)
			continue
		client_print_color(r, id, "%s", line)
	}
	return PLUGIN_HANDLED
}

/*================ Подменю «Ещё» (клавиша 8 в меню на M) ================*/
public cmd_menu(id)
{
	new menu = menu_create("\r[\yЗОМБИ-ПУСТОШЬ\r] \wЕщё", "hub_handler")
	menu_additem(menu, "\wЧёрный рынок \d(за деньги $)", "1")
	menu_additem(menu, "\wПодарок дня", "2")
	menu_additem(menu, "\wПерки привилегий \d(салют, шутки, хвост)", "3")
	menu_additem(menu, "\wМой профиль", "4")
	if (get_user_flags(id) & ADMIN_RCON)
		menu_additem(menu, "\rТест-меню владельца", "5")
	menu_setprop(menu, MPROP_EXITNAME, "Назад")
	menu_setprop(menu, MPROP_BACKNAME, "Назад")
	menu_setprop(menu, MPROP_NEXTNAME, "Далее")
	menu_display(id, menu, 0)
	return PLUGIN_HANDLED
}

public hub_handler(id, menu, item)
{
	menu_destroy(menu)
	if (item == MENU_EXIT)
		return PLUGIN_HANDLED
	switch (item)
	{
		case 0: client_cmd(id, "zpru_market")
		case 1: client_cmd(id, "zpru_gift")
		case 2: client_cmd(id, "zpru_perks")
		case 3: cmd_rank(id)
		case 4: client_cmd(id, "zpru_admin")
	}
	return PLUGIN_HANDLED
}

// Админ-команда для тест-меню: выдать опыт (zpru_xp #userid количество)
public cmd_xp_srv(id, level, cid)
{
	if (!cmd_access(id, level, cid, 3))
		return PLUGIN_HANDLED
	new a[32], b[16]
	read_argv(1, a, charsmax(a)); read_argv(2, b, charsmax(b))
	new t = cmd_target(id, a, CMDTARGET_ALLOW_SELF)
	if (t) AddXp(t, str_to_num(b))
	return PLUGIN_HANDLED
}
