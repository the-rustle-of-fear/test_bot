/*================================================================================
	[ZPRU] МАГАЗИН: «Лавка припасов» (за АММО) и «Чёрный рынок» (за ДЕНЬГИ $)
	--------------------------------------------------------------------
	Открывается клавишей 2 в меню на M (или чат /shop). В одном окне видно ОБА магазина.
	У людей и у зомби - СВОИ товары. Названия и описания - прямо здесь, по-русски
	(не зависят от файлов ZP). Цены - в zpru.cfg.  Ориентир: 1 аммо ~ $150.
	Стандартные предметы ZP (противоядие, гранаты...) открываются третьей кнопкой.
================================================================================*/

#include <amxmodx>
#include <amxmisc>
#include <fun>
#include <cstrike>
#include <fakemeta>
#include <hamsandwich>
#include <cs_maxspeed_api>
#include <cs_ham_bots_api>
#include <zp50_core>
#include <zp50_ammopacks>
#include <zp50_items>
#include <zp50_class_zombie>

#define PLUGIN_NAME		"[ZPRU] Shops: Supplies + Black Market"
#define PLUGIN_VER		"2.0"

#define MAX_AMMO_ITEMS	8
#define MAX_MKT_ITEMS	9
#define TASK_SPEED		6100
#define TASK_GRAV		6200
#define TASK_STOVE		6300
#define TASK_SLOW		6400
#define ID_SPEED		(taskid - TASK_SPEED)
#define ID_GRAV			(taskid - TASK_GRAV)
#define ID_STOVE		(taskid - TASK_STOVE)
#define ID_SLOW			(taskid - TASK_SLOW)

enum { SPEC_NONE = 0, SPEC_SIBIRYAK, SPEC_KALASH, SPEC_LASTOCHKA }

// ---- Лавка припасов (аммо): team 0 = люди, 1 = зомби, 2 = все ----
new const g_AName[MAX_AMMO_ITEMS][] = { "Адреналин", "Каска сапёра", "Аптечка", "Ящик с сюрпризом", "Зелье упыря", "Свежая плоть", "Прыжок кузнечика", "Ярость" }
new const g_ADesc[MAX_AMMO_ITEMS][] = { "скорость +35% на 8 сек", "+60 брони", "+40 HP (до 150)", "случайно $600-2200", "+500 HP", "+300 HP", "лёгкая гравитация 10 сек", "скорость +30% на 10 сек" }
new const g_ATeam[MAX_AMMO_ITEMS]   = { 0, 0, 0, 2, 1, 1, 1, 1 }
new const g_ALimit[MAX_AMMO_ITEMS]  = { 2, 3, 3, 3, 1, 3, 2, 2 }
new const g_ACostDef[MAX_AMMO_ITEMS][] = { "10", "8", "9", "10", "14", "12", "9", "11" }
new g_ACost[MAX_AMMO_ITEMS]

// ---- Чёрный рынок ($) ----
new const g_MName[MAX_MKT_ITEMS][] = { "Обрез «Сибиряк»", "Калаш-Ржавчина", "«Ласточка»", "Противогаз", "Буржуйка", "Набор гранат", "Мясной рулет", "Костяной панцирь", "Жажда крови" }
new const g_MDesc[MAX_MKT_ITEMS][] = { "M3: слабее, зато много патронов", "AK47: слабее, замедляет цель", "Deagle: слабее, убийство лечит +15", "отражает 1 заражение", "+3 HP/сек 12 сек (до 150)", "HE + флешка + дым", "+500 HP", "урон по тебе x0.7 на 12 сек", "скорость +30% на 12 сек" }
new const g_MTeam[MAX_MKT_ITEMS]    = { 0, 0, 0, 0, 0, 0, 1, 1, 1 }
new const g_MLimit[MAX_MKT_ITEMS]   = { 9, 9, 9, 1, 2, 9, 3, 2, 2 }
new const g_MPriceDef[MAX_MKT_ITEMS][] = { "2800", "3200", "1800", "5000", "2200", "3000", "2000", "2500", "1800" }
new g_MPrice[MAX_MKT_ITEMS]

new g_UsedA[33][MAX_AMMO_ITEMS], g_UsedM[33][MAX_MKT_ITEMS]
new g_Special[33]
new bool:g_HasMask[33]
new g_StoveTicks[33]
new Float:g_BoneUntil[33]
new bool:g_Mode[33]				// какой список открыт: true = аммо, false = деньги
new cvar_stove_cap

public plugin_init()
{
	register_plugin(PLUGIN_NAME, PLUGIN_VER, "ZPRU")
	register_dictionary("zpru.txt")

	new name[40]
	for (new i = 0; i < MAX_AMMO_ITEMS; i++)
	{
		formatex(name, charsmax(name), "zpru_cost_a%d", i)
		g_ACost[i] = register_cvar(name, g_ACostDef[i])
	}
	for (new i = 0; i < MAX_MKT_ITEMS; i++)
	{
		formatex(name, charsmax(name), "zpru_price_m%d", i)
		g_MPrice[i] = register_cvar(name, g_MPriceDef[i])
	}
	cvar_stove_cap = register_cvar("zpru_stove_cap", "150")

	register_clcmd("zpru_shop", "cmd_shop")
	register_clcmd("zpru_market", "cmd_market")
	register_clcmd("say /shop", "cmd_shop")
	register_clcmd("say_team /shop", "cmd_shop")
	register_clcmd("say /market", "cmd_market")
	register_clcmd("say /bm", "cmd_market")
	register_event("HLTV", "event_round_start", "a", "1=0", "2=0")

	RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage")
	RegisterHamBots(Ham_TakeDamage, "fw_TakeDamage")
	RegisterHam(Ham_Killed, "player", "fw_Killed_Post", 1)
	RegisterHamBots(Ham_Killed, "fw_Killed_Post", 1)
}

public event_round_start()
{
	for (new id = 1; id <= 32; id++)
	{
		arrayset(g_UsedA[id], 0, MAX_AMMO_ITEMS)
		arrayset(g_UsedM[id], 0, MAX_MKT_ITEMS)
		g_Special[id] = SPEC_NONE
		g_HasMask[id] = false
		g_BoneUntil[id] = 0.0
		StopTimers(id)
	}
}

/*=================== Главное окно магазина ===================*/
public cmd_shop(id)
{
	if (!is_user_alive(id))
	{
		client_print(id, print_chat, "[Магазин] Мёртвые не покупают.")
		return PLUGIN_HANDLED
	}
	new menu = menu_create("\r[\yМАГАЗИН\r]", "shop_handler"), line[80]
	formatex(line, charsmax(line), "\wЛавка припасов \d(у тебя %d аммо)", zp_ammopacks_get(id))
	menu_additem(menu, line, "1")
	formatex(line, charsmax(line), "\wЧёрный рынок \d(у тебя $%d)", cs_get_user_money(id))
	menu_additem(menu, line, "2")
	menu_additem(menu, "\wСтандартные предметы ZP \d(за аммо)", "3")
	menu_setprop(menu, MPROP_EXITNAME, "Выход")
	menu_display(id, menu, 0)
	return PLUGIN_HANDLED
}

public shop_handler(id, menu, item)
{
	menu_destroy(menu)
	if (item == MENU_EXIT || !is_user_alive(id))
		return PLUGIN_HANDLED
	switch (item)
	{
		case 0: ShowList(id, true)
		case 1: ShowList(id, false)
		case 2: zp_items_show_menu(id)
	}
	return PLUGIN_HANDLED
}

public cmd_market(id)
{
	if (!is_user_alive(id)) return PLUGIN_HANDLED
	ShowList(id, false)
	return PLUGIN_HANDLED
}

/*=================== Список товаров ===================*/
ShowList(id, bool:ammo)
{
	g_Mode[id] = ammo
	new bool:zombie = zp_core_is_zombie(id) ? true : false
	new menu, line[120], num[6], cb = menu_makecallback("list_cb")
	if (ammo)
	{
		formatex(line, charsmax(line), "\r[\yЛАВКА ПРИПАСОВ\r] \d%s \w| %d аммо", zombie ? "зомби" : "люди", zp_ammopacks_get(id))
		menu = menu_create(line, "list_handler")
		for (new i = 0; i < MAX_AMMO_ITEMS; i++)
		{
			if (g_ATeam[i] != 2 && (g_ATeam[i] == 1) != zombie) continue
			formatex(line, charsmax(line), "\w%s \y%d аммо \d- %s", g_AName[i], get_pcvar_num(g_ACost[i]), g_ADesc[i])
			num_to_str(i, num, charsmax(num))
			menu_additem(menu, line, num, 0, cb)
		}
	}
	else
	{
		formatex(line, charsmax(line), "\r[\yЧЁРНЫЙ РЫНОК\r] \d%s \w| $%d", zombie ? "зомби" : "люди", cs_get_user_money(id))
		menu = menu_create(line, "list_handler")
		for (new i = 0; i < MAX_MKT_ITEMS; i++)
		{
			if ((g_MTeam[i] == 1) != zombie) continue
			formatex(line, charsmax(line), "\w%s \y$%d \d- %s", g_MName[i], get_pcvar_num(g_MPrice[i]), g_MDesc[i])
			num_to_str(i, num, charsmax(num))
			menu_additem(menu, line, num, 0, cb)
		}
	}
	menu_setprop(menu, MPROP_EXITNAME, "Выход")
	menu_setprop(menu, MPROP_BACKNAME, "Назад")
	menu_setprop(menu, MPROP_NEXTNAME, "Далее")
	menu_display(id, menu, 0)
}

public list_cb(id, menu, item)
{
	new data[6], dummy
	menu_item_getinfo(menu, item, dummy, data, charsmax(data), _, _, dummy)
	new idx = str_to_num(data)
	if (g_Mode[id])
	{
		if (zp_ammopacks_get(id) < get_pcvar_num(g_ACost[idx])) return ITEM_DISABLED
		if (g_UsedA[id][idx] >= g_ALimit[idx]) return ITEM_DISABLED
		if (idx == 1 && get_user_armor(id) >= 100) return ITEM_DISABLED
	}
	else
	{
		if (cs_get_user_money(id) < get_pcvar_num(g_MPrice[idx])) return ITEM_DISABLED
		if (g_UsedM[id][idx] >= g_MLimit[idx]) return ITEM_DISABLED
		if (idx == 3 && g_HasMask[id]) return ITEM_DISABLED
	}
	return ITEM_ENABLED
}

public list_handler(id, menu, item)
{
	if (item == MENU_EXIT || !is_user_alive(id))
	{
		menu_destroy(menu)
		return PLUGIN_HANDLED
	}
	new data[6], dummy
	menu_item_getinfo(menu, item, dummy, data, charsmax(data), _, _, dummy)
	menu_destroy(menu)
	new idx = str_to_num(data)
	if (g_Mode[id])
	{
		new cost = get_pcvar_num(g_ACost[idx])
		if (zp_ammopacks_get(id) < cost) { client_print(id, print_chat, "[Лавка] Не хватает аммо."); return PLUGIN_HANDLED; }
		zp_ammopacks_set(id, zp_ammopacks_get(id) - cost)
		g_UsedA[id][idx]++
		DoAmmoItem(id, idx)
	}
	else
	{
		new price = get_pcvar_num(g_MPrice[idx])
		if (cs_get_user_money(id) < price) { client_print(id, print_chat, "[Рынок] Не хватает денег."); return PLUGIN_HANDLED; }
		cs_set_user_money(id, cs_get_user_money(id) - price)
		g_UsedM[id][idx]++
		DoMarketItem(id, idx)
	}
	ShowList(id, g_Mode[id])		// остаёмся в магазине, можно купить ещё
	return PLUGIN_HANDLED
}

/*=================== Эффекты: Лавка (аммо) ===================*/
DoAmmoItem(id, idx)
{
	switch (idx)
	{
		case 0: { StartSpeed(id, 1.35, 8.0); client_print(id, print_chat, "[Лавка] Адреналин! Скорость +35% на 8 секунд."); }
		case 1: { cs_set_user_armor(id, min(get_user_armor(id) + 60, 100), CS_ARMOR_VESTHELM); client_print(id, print_chat, "[Лавка] Каска сапёра: +60 брони."); }
		case 2: { set_user_health(id, min(get_user_health(id) + 40, 150)); client_print(id, print_chat, "[Лавка] Аптечка: +40 HP."); }
		case 3:
		{
			new prize = random_num(6, 22) * 100
			cs_set_user_money(id, min(cs_get_user_money(id) + prize, 16000))
			client_print(id, print_chat, "[Лавка] В ящике было $%d!", prize)
		}
		case 4: { set_user_health(id, min(get_user_health(id) + 500, 3000)); client_print(id, print_chat, "[Лавка] Зелье упыря: +500 HP!"); }
		case 5: { set_user_health(id, min(get_user_health(id) + 300, 3000)); client_print(id, print_chat, "[Лавка] Свежая плоть: +300 HP!"); }
		case 6:
		{
			set_user_gravity(id, 0.35)
			remove_task(id + TASK_GRAV)
			set_task(10.0, "task_grav_end", id + TASK_GRAV)
			client_print(id, print_chat, "[Лавка] Прыжок кузнечика: 10 секунд лёгкой гравитации!")
		}
		case 7: { StartSpeed(id, 1.30, 10.0); client_print(id, print_chat, "[Лавка] Ярость! Скорость +30% на 10 секунд."); }
	}
}

/*=================== Эффекты: Чёрный рынок ($) ===================*/
DoMarketItem(id, idx)
{
	switch (idx)
	{
		case 0:
		{
			drop_primary(id); give_item(id, "weapon_m3"); cs_set_user_bpammo(id, CSW_M3, 40)
			g_Special[id] = SPEC_SIBIRYAK
			client_print(id, print_chat, "[Рынок] «Сибиряк»: слабее обычного M3, зато патронов много.")
		}
		case 1:
		{
			drop_primary(id); give_item(id, "weapon_ak47"); cs_set_user_bpammo(id, CSW_AK47, 90)
			g_Special[id] = SPEC_KALASH
			client_print(id, print_chat, "[Рынок] Калаш-Ржавчина: урон ниже, зато цель замедляется.")
		}
		case 2:
		{
			drop_secondary(id); give_item(id, "weapon_deagle"); cs_set_user_bpammo(id, CSW_DEAGLE, 70)
			g_Special[id] = SPEC_LASTOCHKA
			client_print(id, print_chat, "[Рынок] «Ласточка»: убил зомби - вылечился на 15 HP.")
		}
		case 3: { g_HasMask[id] = true; client_print(id, print_chat, "[Рынок] Противогаз надет: следующее заражение будет отражено."); }
		case 4:
		{
			g_StoveTicks[id] = 12
			remove_task(id + TASK_STOVE)
			set_task(1.0, "task_stove", id + TASK_STOVE, _, _, "b")
			client_print(id, print_chat, "[Рынок] Буржуйка греет: +3 HP в секунду 12 секунд (до %d HP).", max(100, get_pcvar_num(cvar_stove_cap)))
		}
		case 5: { give_item(id, "weapon_hegrenade"); give_item(id, "weapon_flashbang"); give_item(id, "weapon_smokegrenade"); }
		case 6: { set_user_health(id, min(get_user_health(id) + 500, 3000)); client_print(id, print_chat, "[Рынок] Мясной рулет: +500 HP!"); }
		case 7: { g_BoneUntil[id] = get_gametime() + 12.0; client_print(id, print_chat, "[Рынок] Костяной панцирь: урон по тебе x0.7 на 12 секунд."); }
		case 8: { StartSpeed(id, 1.30, 12.0); client_print(id, print_chat, "[Рынок] Жажда крови: скорость +30% на 12 секунд."); }
	}
}

StartSpeed(id, Float:mult, Float:secs)
{
	cs_set_player_maxspeed(id, mult, true)
	remove_task(id + TASK_SPEED)
	set_task(secs, "task_speed_end", id + TASK_SPEED)
}

public task_speed_end(taskid)
{
	new id = ID_SPEED
	if (is_user_connected(id)) cs_reset_player_maxspeed(id)
}

public task_grav_end(taskid)
{
	new id = ID_GRAV
	if (!is_user_alive(id)) return
	new cls = zp_class_zombie_get_current(id)
	new Float:g = 1.0
	if (cls >= 0 && zp_core_is_zombie(id)) g = zp_class_zombie_get_gravity(cls)
	set_user_gravity(id, g)
}

public task_stove(taskid)
{
	new id = ID_STOVE
	if (!is_user_alive(id) || zp_core_is_zombie(id) || g_StoveTicks[id] <= 0)
	{
		remove_task(taskid)
		return
	}
	g_StoveTicks[id]--
	set_user_health(id, min(get_user_health(id) + 3, max(100, get_pcvar_num(cvar_stove_cap))))
}

drop_primary(id)
{
	new weapons[32], num, name[24]
	get_user_weapons(id, weapons, num)
	for (new i = 0; i < num; i++)
		if ((1<<weapons[i]) & ((1<<CSW_M3)|(1<<CSW_XM1014)|(1<<CSW_MAC10)|(1<<CSW_TMP)|(1<<CSW_MP5NAVY)|(1<<CSW_UMP45)|(1<<CSW_P90)|(1<<CSW_GALIL)|(1<<CSW_FAMAS)|(1<<CSW_AK47)|(1<<CSW_M4A1)|(1<<CSW_SG552)|(1<<CSW_AUG)|(1<<CSW_SCOUT)|(1<<CSW_AWP)|(1<<CSW_G3SG1)|(1<<CSW_SG550)|(1<<CSW_M249)))
		{
			get_weaponname(weapons[i], name, charsmax(name))
			engclient_cmd(id, "drop", name)
		}
}

drop_secondary(id)
{
	new weapons[32], num, name[24]
	get_user_weapons(id, weapons, num)
	for (new i = 0; i < num; i++)
		if ((1<<weapons[i]) & ((1<<CSW_USP)|(1<<CSW_GLOCK18)|(1<<CSW_DEAGLE)|(1<<CSW_P228)|(1<<CSW_ELITE)|(1<<CSW_FIVESEVEN)))
		{
			get_weaponname(weapons[i], name, charsmax(name))
			engclient_cmd(id, "drop", name)
		}
}

/*=================== Урон: особое оружие, панцирь ===================*/
public fw_TakeDamage(victim, inflictor, attacker, Float:damage, damage_type)
{
	// Костяной панцирь зомби: -30% входящего урона
	if (is_user_alive(victim) && g_BoneUntil[victim] > get_gametime())
	{
		SetHamParamFloat(4, damage * 0.7)
		damage *= 0.7
	}
	if (victim == attacker || attacker < 1 || attacker > 32 || !is_user_alive(attacker) || !is_user_alive(victim))
		return HAM_HANDLED
	if (zp_core_is_zombie(attacker) || !zp_core_is_zombie(victim) || !(damage_type & DMG_BULLET))
		return HAM_HANDLED
	new wpn = get_user_weapon(attacker)
	switch (g_Special[attacker])
	{
		case SPEC_SIBIRYAK: if (wpn == CSW_M3) { SetHamParamFloat(4, damage * 0.85); return HAM_HANDLED; }
		case SPEC_KALASH:
		{
			if (wpn == CSW_AK47)
			{
				SetHamParamFloat(4, damage * 0.80)
				cs_set_player_maxspeed(victim, 0.75, true)
				remove_task(victim + TASK_SLOW)
				set_task(1.0, "task_slow_end", victim + TASK_SLOW)
				return HAM_HANDLED
			}
		}
		case SPEC_LASTOCHKA: if (wpn == CSW_DEAGLE) { SetHamParamFloat(4, damage * 0.75); return HAM_HANDLED; }
	}
	return HAM_HANDLED
}

public task_slow_end(taskid)
{
	new id = ID_SLOW
	if (is_user_connected(id)) cs_reset_player_maxspeed(id)
}

public fw_Killed_Post(victim, attacker, shouldgib)
{
	StopTimers(victim)
	if (victim == attacker || attacker < 1 || attacker > 32 || !is_user_alive(attacker))
		return
	if (g_Special[attacker] == SPEC_LASTOCHKA && get_user_weapon(attacker) == CSW_DEAGLE
	&& zp_core_is_zombie(victim) && !zp_core_is_zombie(attacker))
		set_user_health(attacker, min(get_user_health(attacker) + 15, 100))
}

// Противогаз: отражаем заражение
public zp_fw_core_infect_pre(id, attacker)
{
	if (g_HasMask[id] && attacker > 0 && attacker != id)
	{
		g_HasMask[id] = false
		client_print(id, print_chat, "[Рынок] Противогаз спас тебя от заражения! Он больше не пригоден.")
		client_print(attacker, print_chat, "[Чума] Цель была в противогазе...")
		return PLUGIN_HANDLED
	}
	return PLUGIN_CONTINUE
}

public zp_fw_core_infect_post(id, attacker)
{
	g_Special[id] = SPEC_NONE
	g_HasMask[id] = false
	StopTimers(id)
}

public zp_fw_core_cure_post(id, attacker)
{
	g_Special[id] = SPEC_NONE
	StopTimers(id)
}

public client_disconnected(id)
{
	g_Special[id] = SPEC_NONE
	g_HasMask[id] = false
	g_BoneUntil[id] = 0.0
	StopTimers(id)
}

StopTimers(id)
{
	remove_task(id + TASK_SPEED)
	remove_task(id + TASK_GRAV)
	remove_task(id + TASK_STOVE)
	remove_task(id + TASK_SLOW)
}
