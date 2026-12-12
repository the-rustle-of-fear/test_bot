/*================================================================================
	[ZPRU] «Ежедневный Дар» - подарки, серия дней и подарочные классы
	--------------------------------------------------------------------
	/gift - забрать подарок дня. Заходишь каждый день подряд - серия растёт
	(7 дней, потом цикл заново). Пропустил день - серия с нуля.

	День 1: 5 аммо          День 5: 12 аммо
	День 2: $800            День 6: $2500
	День 3: 8 аммо          День 7: ПОДАРОЧНЫЙ КЛАСС на 3 раунда
	День 4: $1500 + 4 аммо  (+ у каждого подарка 15% шанс на класс)

	ПОДАРОЧНЫЕ КЛАССЫ (действуют только за людей, по одному раунду):
	  БЕРСЕРК - быстрее, нож бьёт втрое сильнее
	  ЛЕТУН   - низкая гравитация, чуть быстрее
	  ЗВЕРЬ   - 150 HP, быстрее, тёмное свечение
	  ПРИЗРАК - почти невидим, но всего 70 HP

	Привилегии увеличивают подарок (метка m/o в users.ini).
	Данные хранятся в nvault (MySQL не нужен).
================================================================================*/

#include <amxmodx>
#include <amxmisc>
#include <fun>
#include <cstrike>
#include <nvault>
#include <fakemeta>
#include <fakemeta_util>
#include <zp50_gamemodes>
#include <hamsandwich>
#include <cs_maxspeed_api>
#include <cs_ham_bots_api>
#include <zp50_core>
#include <zp50_ammopacks>

#define PLUGIN_NAME		"[ZPRU] Daily Gift"
#define PLUGIN_VER		"1.0"

#define TASK_APPLY		7100
#define TASK_REMIND		7200
#define ID_APPLY		(taskid - TASK_APPLY)
#define ID_REMIND		(taskid - TASK_REMIND)

enum { GIFT_NONE = 0, GIFT_BERSERK, GIFT_FLIER, GIFT_BEAST, GIFT_GHOST }
new const g_GiftNames[][] = { "-", "БЕРСЕРК", "ЛЕТУН", "ЗВЕРЬ", "ПРИЗРАК" }

new g_Vault

// ---- Коробки на карте ----
#define MAX_BOX			6
#define MAX_PTS			64
#define TASK_BOXTICK	7300
#define TASK_BOXSPAWN	7400
#define TASK_TRIAL		7500
#define ID_TRIAL		(taskid - TASK_TRIAL)
new g_Box[MAX_BOX], g_BoxType[MAX_BOX], Float:g_BoxBorn[MAX_BOX]
new Float:g_Pts[MAX_PTS][3], g_PtCount
new g_SprWhite
new g_TrialFlag[33], g_TrialEnd[33]
new cvar_box_start, cvar_box_max, cvar_box_period, cvar_zloot
new g_LastDay[33], g_Streak[33]
new g_Active[33]							// класс, действующий СЕЙЧАС в этом раунде
new g_GiftClass[33], g_GiftRounds[33]		// какой подарочный класс и сколько раундов осталось
new bool:g_Loaded[33]
new cvar_tz, cvar_mult_m, cvar_mult_o, cvar_class_chance

public plugin_init()
{
	register_plugin(PLUGIN_NAME, PLUGIN_VER, "ZPRU")

	cvar_tz           = register_cvar("zpru_gift_timezone", "3")      // часовой пояс (3 = Москва)
	cvar_mult_m       = register_cvar("zpru_gift_mult_m", "1.25")     // множитель для метки m
	cvar_mult_o       = register_cvar("zpru_gift_mult_o", "1.50")     // множитель для метки o
	cvar_class_chance = register_cvar("zpru_gift_class_chance", "15") // % шанс подарочного класса

	register_clcmd("say /gift", "cmd_gift")
	register_clcmd("say_team /gift", "cmd_gift")
	register_clcmd("say /podarok", "cmd_gift")

	RegisterHam(Ham_TakeDamage, "player", "fw_TakeDamage")
	RegisterHamBots(Ham_TakeDamage, "fw_TakeDamage")

	g_Vault = nvault_open("zpru_gifts")

	cvar_box_start  = register_cvar("zpru_box_start", "2")      // коробок в начале раунда
	cvar_box_max    = register_cvar("zpru_box_max", "4")        // максимум одновременно
	cvar_box_period = register_cvar("zpru_box_period", "70.0")  // сек между новыми коробками
	cvar_zloot      = register_cvar("zpru_zombie_loot", "8")    // % шанс дропа с убитого зомби

	register_clcmd("zpru_gift", "cmd_gift")                     // из меню на M, без чата
	register_concmd("zpru_spawnbox", "cmd_spawnbox", ADMIN_RCON, "- создать подарочную коробку у себя")
	register_concmd("zpru_trial", "cmd_trial", ADMIN_RCON, "<ник> <1-2> <минут> - пробная привилегия")
	RegisterHam(Ham_Killed, "player", "fw_BoxKilled_Post", 1)
	RegisterHamBots(Ham_Killed, "fw_BoxKilled_Post", 1)
}

public plugin_precache()
{
	precache_model("models/w_backpack.mdl")				// стандартная модель CS
	g_SprWhite = precache_model("sprites/ledglow.spr")
}

public plugin_cfg()
{
	LoadPts()
}

public plugin_end()
{
	if (g_Vault != INVALID_HANDLE)
		nvault_close(g_Vault)
}

/*================ Загрузка/сохранение ================*/
GetKey(id, key[], len)
{
	new auth[34]
	get_user_authid(id, auth, charsmax(auth))
	// Для локальных тестов (LAN/pending) ключом служит ник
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
	g_LastDay[id] = 0
	g_Streak[id] = 0
	g_GiftClass[id] = GIFT_NONE
	g_GiftRounds[id] = 0
	g_Loaded[id] = false
	if (is_user_bot(id) || is_user_hltv(id))
		return

	new key[40], data[48]
	GetKey(id, key, charsmax(key))
	if (nvault_get(g_Vault, key, data, charsmax(data)))
	{
		new a[12], b[12], c[12], d[12]
		parse(data, a, charsmax(a), b, charsmax(b), c, charsmax(c), d, charsmax(d))
		g_LastDay[id] = str_to_num(a)
		g_Streak[id] = str_to_num(b)
		g_GiftClass[id] = str_to_num(c)
		g_GiftRounds[id] = str_to_num(d)
	}
	g_Loaded[id] = true
	set_task(25.0, "task_remind", id + TASK_REMIND)
}

SaveData(id)
{
	if (!g_Loaded[id]) return
	new key[40], data[48]
	GetKey(id, key, charsmax(key))
	formatex(data, charsmax(data), "%d %d %d %d", g_LastDay[id], g_Streak[id], g_GiftClass[id], g_GiftRounds[id])
	nvault_set(g_Vault, key, data)
}

public client_disconnected(id)
{
	remove_task(id + TASK_APPLY)
	remove_task(id + TASK_REMIND)
	SaveData(id)
	g_Loaded[id] = false
	g_Active[id] = GIFT_NONE
}

public task_remind(taskid)
{
	new id = ID_REMIND
	if (!is_user_connected(id)) return
	if (g_LastDay[id] != Today())
		client_print(id, print_chat, "[Дар] Тебя ждёт подарок дня! Напиши /gift (серия: %d)", g_Streak[id])
}

Today()
{
	return (get_systime() + get_pcvar_num(cvar_tz) * 3600) / 86400
}

/*================ Получение подарка ================*/
public cmd_gift(id)
{
	if (!g_Loaded[id])
	{
		client_print(id, print_chat, "[Дар] Подожди, данные ещё загружаются.")
		return PLUGIN_HANDLED
	}
	new today = Today()
	if (g_LastDay[id] == today)
	{
		new left = (today + 1) * 86400 - (get_systime() + get_pcvar_num(cvar_tz) * 3600)
		client_print(id, print_chat, "[Дар] Сегодня подарок уже получен. Следующий через %d ч %d мин. Серия: %d", left / 3600, (left % 3600) / 60, g_Streak[id])
		if (g_GiftRounds[id] > 0)
			client_print(id, print_chat, "[Дар] Подарочный класс %s: осталось раундов - %d", g_GiftNames[g_GiftClass[id]], g_GiftRounds[id])
		return PLUGIN_HANDLED
	}

	// Серия
	if (g_LastDay[id] == today - 1)
		g_Streak[id] = (g_Streak[id] >= 7) ? 1 : g_Streak[id] + 1
	else
		g_Streak[id] = 1
	g_LastDay[id] = today

	new Float:mult = 1.0
	new flags = get_user_flags(id)
	if (flags & ADMIN_LEVEL_C)
		mult = get_pcvar_float(cvar_mult_o)
	else if (flags & ADMIN_LEVEL_A)
		mult = get_pcvar_float(cvar_mult_m)

	new packs, money, bool:classgift
	switch (g_Streak[id])
	{
		case 1: packs = 5
		case 2: money = 800
		case 3: packs = 8
		case 4: { money = 1500; packs = 4; }
		case 5: packs = 12
		case 6: money = 2500
		case 7: classgift = true
	}
	packs = floatround(packs * mult)
	money = floatround(money * mult)
	if (!classgift && random_num(1, 100) <= get_pcvar_num(cvar_class_chance))
		classgift = true

	if (packs > 0)
		zp_ammopacks_set(id, zp_ammopacks_get(id) + packs)
	if (money > 0)
		cs_set_user_money(id, min(cs_get_user_money(id) + money, 16000))

	client_print(id, print_chat, "[Дар] День серии: %d/7. Получено: %d аммо, $%d", g_Streak[id], packs, money)

	if (classgift)
	{
		g_GiftClass[id] = random_num(GIFT_BERSERK, GIFT_GHOST)
		g_GiftRounds[id] = 3
		client_print(id, print_chat, "[Дар] ПОДАРОЧНЫЙ КЛАСС: %s на 3 раунда! Действует за людей.", g_GiftNames[g_GiftClass[id]])
		if (is_user_alive(id) && !zp_core_is_zombie(id))
			set_task(0.3, "task_apply", id + TASK_APPLY)
	}
	SaveData(id)
	return PLUGIN_HANDLED
}

/*================ Применение класса ================*/
public zp_fw_core_cure_post(id, attacker)
{
	// Человек появился (спавн/вылечили) - даём подарочный класс чуть позже,
	// чтобы класс ZP успел выставить скорость и здоровье
	remove_task(id + TASK_APPLY)
	ClearEffects(id)
	if (g_GiftClass[id] != GIFT_NONE && g_GiftRounds[id] > 0)
		set_task(0.6, "task_apply", id + TASK_APPLY)
}

public zp_fw_core_infect_post(id, attacker)
{
	remove_task(id + TASK_APPLY)
	ClearEffects(id)
}

public task_apply(taskid)
{
	new id = ID_APPLY
	if (!is_user_alive(id) || zp_core_is_zombie(id) || g_GiftClass[id] == GIFT_NONE || g_GiftRounds[id] <= 0)
		return

	new cls = g_GiftClass[id]
	g_Active[id] = cls
	g_GiftRounds[id]--
	switch (cls)
	{
		case GIFT_BERSERK:
		{
			cs_set_player_maxspeed(id, 1.2, true)
			set_user_rendering(id, kRenderFxGlowShell, 200, 20, 20, kRenderNormal, 8)
		}
		case GIFT_FLIER:
		{
			set_user_gravity(id, 0.45)
			cs_set_player_maxspeed(id, 1.1, true)
			set_user_rendering(id, kRenderFxGlowShell, 80, 160, 255, kRenderNormal, 6)
		}
		case GIFT_BEAST:
		{
			set_user_health(id, 150)
			cs_set_player_maxspeed(id, 1.15, true)
			set_user_rendering(id, kRenderFxGlowShell, 110, 70, 20, kRenderNormal, 14)
		}
		case GIFT_GHOST:
		{
			set_user_health(id, 70)
			set_user_rendering(id, kRenderFxNone, 0, 0, 0, kRenderTransAlpha, 60)
		}
	}
	client_print(id, print_chat, "[Дар] Ты - %s! Раундов осталось: %d", g_GiftNames[cls], g_GiftRounds[id])
	if (g_GiftRounds[id] <= 0)
		g_GiftClass[id] = GIFT_NONE
	SaveData(id)
}

// Берсерк бьёт ножом втрое сильнее
public fw_TakeDamage(victim, inflictor, attacker, Float:damage, damage_type)
{
	if (victim == attacker || !is_user_alive(attacker) || !is_user_alive(victim))
		return HAM_IGNORED
	if (g_Active[attacker] == GIFT_BERSERK && !zp_core_is_zombie(attacker) && zp_core_is_zombie(victim)
	&& get_user_weapon(attacker) == CSW_KNIFE)
	{
		SetHamParamFloat(4, damage * 3.0)
		return HAM_HANDLED
	}
	return HAM_IGNORED
}

ClearEffects(id)
{
	if (g_Active[id] != GIFT_NONE && is_user_connected(id))
		set_user_rendering(id, kRenderFxNone, 0, 0, 0, kRenderNormal, 0)
	g_Active[id] = GIFT_NONE
}


/*=====================================================================
	ПОДАРОЧНЫЕ КОРОБКИ НА КАРТЕ + ДРОП С ЗОМБИ + ПРОБНЫЕ ПРИВИЛЕГИИ
	Точки берутся из configs/zpru_points/<карта>.ini (общие с алтарями),
	если файла нет - из спавнов карты.
=====================================================================*/
LoadPts()
{
	new cfgdir[96], map[32], path[128]
	get_localinfo("amxx_configsdir", cfgdir, charsmax(cfgdir))
	get_mapname(map, charsmax(map))
	formatex(path, charsmax(path), "%s/zpru_points/%s.ini", cfgdir, map)
	g_PtCount = 0
	new f = fopen(path, "rt")
	if (f)
	{
		new line[96], sx[16], sy[16], sz[16]
		while (!feof(f) && g_PtCount < MAX_PTS)
		{
			fgets(f, line, charsmax(line))
			trim(line)
			if (!line[0] || line[0] == ';' || line[0] == '/')
				continue
			parse(line, sx, charsmax(sx), sy, charsmax(sy), sz, charsmax(sz))
			g_Pts[g_PtCount][0] = str_to_float(sx)
			g_Pts[g_PtCount][1] = str_to_float(sy)
			g_Pts[g_PtCount][2] = str_to_float(sz)
			g_PtCount++
		}
		fclose(f)
	}
	if (g_PtCount == 0)
	{
		new ent = -1, Float:org[3]
		while ((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", "info_player_deathmatch")) > 0 && g_PtCount < MAX_PTS)
		{
			pev(ent, pev_origin, org)
			g_Pts[g_PtCount][0] = org[0]; g_Pts[g_PtCount][1] = org[1]; g_Pts[g_PtCount][2] = org[2]
			g_PtCount++
		}
	}
}

// type: 0 - подарок (берёт любой), 1 - дроп зомби (берут только зомби)
SpawnBox(type, const Float:org[3])
{
	new slot = -1
	for (new i = 0; i < MAX_BOX; i++)
		if (!g_Box[i] || !pev_valid(g_Box[i])) { slot = i; break; }
	if (slot == -1) return 0

	new ent = engfunc(EngFunc_CreateNamedEntity, engfunc(EngFunc_AllocString, "info_target"))
	if (!pev_valid(ent)) return 0
	set_pev(ent, pev_classname, "zpru_box")
	engfunc(EngFunc_SetModel, ent, "models/w_backpack.mdl")
	engfunc(EngFunc_SetSize, ent, Float:{-8.0, -8.0, 0.0}, Float:{8.0, 8.0, 16.0})
	set_pev(ent, pev_movetype, MOVETYPE_NONE)
	set_pev(ent, pev_solid, SOLID_NOT)
	engfunc(EngFunc_SetOrigin, ent, org)
	// мягкое свечение (амплитуда <= 15, чтобы не резало глаза): золотой - подарок, красно-бурый - дроп зомби
	if (type == 0) fm_set_rendering(ent, kRenderFxGlowShell, 200, 170, 60, kRenderNormal, 12)
	else           fm_set_rendering(ent, kRenderFxGlowShell, 150, 70, 50, kRenderNormal, 10)
	g_Box[slot] = ent
	g_BoxType[slot] = type
	g_BoxBorn[slot] = get_gametime()
	return ent
}

CountBoxes()
{
	new n
	for (new i = 0; i < MAX_BOX; i++)
		if (g_Box[i] && pev_valid(g_Box[i])) n++
	return n
}

ClearBoxes()
{
	for (new i = 0; i < MAX_BOX; i++)
	{
		if (g_Box[i] && pev_valid(g_Box[i]))
			engfunc(EngFunc_RemoveEntity, g_Box[i])
		g_Box[i] = 0
	}
}

SpawnRandomGiftBox()
{
	if (g_PtCount < 1 || CountBoxes() >= get_pcvar_num(cvar_box_max))
		return
	new Float:org[3]
	new idx = random_num(0, g_PtCount - 1)
	org[0] = g_Pts[idx][0]; org[1] = g_Pts[idx][1]; org[2] = g_Pts[idx][2] - 20.0
	if (SpawnBox(0, org))
	{
		client_print(0, print_chat, "[Дар] На карте появилась ПОДАРОЧНАЯ КОРОБКА - ищи золотой столб света!")
	}
}

public zp_fw_gamemodes_start()
{
	ClearBoxes()
	remove_task(TASK_BOXTICK)
	remove_task(TASK_BOXSPAWN)
	for (new i = 0; i < get_pcvar_num(cvar_box_start); i++)
		SpawnRandomGiftBox()
	set_task(0.3, "task_box_tick", TASK_BOXTICK, _, _, "b")
	set_task(get_pcvar_float(cvar_box_period), "task_box_spawn", TASK_BOXSPAWN, _, _, "b")
}

public zp_fw_gamemodes_end()
{
	remove_task(TASK_BOXTICK)
	remove_task(TASK_BOXSPAWN)
	ClearBoxes()
}

public task_box_spawn()
{
	SpawnRandomGiftBox()
}

public task_box_tick()
{
	static Float:org[3], Float:bo[3], Float:now, tick
	now = get_gametime()
	tick++
	for (new i = 0; i < MAX_BOX; i++)
	{
		if (!g_Box[i]) continue
		if (!pev_valid(g_Box[i])) { g_Box[i] = 0; continue; }
		// дроп зомби исчезает через 25 секунд
		if (g_BoxType[i] == 1 && now - g_BoxBorn[i] > 25.0)
		{
			engfunc(EngFunc_RemoveEntity, g_Box[i]); g_Box[i] = 0
			continue
		}
		pev(g_Box[i], pev_origin, bo)
		// столб света над подарком (раз в ~3 сек)
		if (g_BoxType[i] == 0 && (tick % 10) == 0)
		{
			message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
			write_byte(TE_BEAMPOINTS)
			engfunc(EngFunc_WriteCoord, bo[0]); engfunc(EngFunc_WriteCoord, bo[1]); engfunc(EngFunc_WriteCoord, bo[2])
			engfunc(EngFunc_WriteCoord, bo[0]); engfunc(EngFunc_WriteCoord, bo[1]); engfunc(EngFunc_WriteCoord, bo[2] + 220.0)
			write_short(g_SprWhite)
			write_byte(0); write_byte(0); write_byte(35); write_byte(8); write_byte(0)
			write_byte(230); write_byte(190); write_byte(70); write_byte(150); write_byte(0)
			message_end()
		}
		for (new id = 1; id <= 32; id++)
		{
			if (!is_user_alive(id)) continue
			if (g_BoxType[i] == 1 && !zp_core_is_zombie(id)) continue
			pev(id, pev_origin, org)
			new Float:dx = org[0] - bo[0], Float:dy = org[1] - bo[1], Float:dz = org[2] - bo[2]
			if (dz < 0.0) dz = -dz
			if (dz > 90.0 || (dx * dx + dy * dy) > 4900.0) continue		// радиус 70
			GiveBoxReward(id, g_BoxType[i])
			engfunc(EngFunc_RemoveEntity, g_Box[i]); g_Box[i] = 0
			break
		}
	}
}

GiveBoxReward(id, type)
{
	new roll = random_num(1, 100), name[32]
	get_user_name(id, name, charsmax(name))
	if (type == 1)
	{
		// ДРОП ЗОМБИ: помогает зомби против лагерей
		if (roll <= 40)       { set_user_health(id, min(get_user_health(id) + 400, 3000)); client_print(id, print_chat, "[Дроп] Гнилое мясо: +400 HP!"); }
		else if (roll <= 75)  { StartSpeed(id, 1.30, 8.0); client_print(id, print_chat, "[Дроп] Выброс ярости: ты быстрее 8 секунд!"); }
		else                  { set_user_gravity(id, 0.4); set_task(10.0, "task_gravity_reset", id + TASK_APPLY + 500); client_print(id, print_chat, "[Дроп] Пружинные лапы: 10 секунд лёгкой гравитации!"); }
		return
	}
	if (zp_core_is_zombie(id))
	{
		if (roll <= 40)      { set_user_health(id, min(get_user_health(id) + 300, 3000)); client_print(id, print_chat, "[Дар] Подарок: +300 HP!"); }
		else if (roll <= 70) { StartSpeed(id, 1.25, 8.0); client_print(id, print_chat, "[Дар] Подарок: ускорение на 8 секунд!"); }
		else                 { new p = random_num(2, 4); zp_ammopacks_set(id, zp_ammopacks_get(id) + p); client_print(id, print_chat, "[Дар] Подарок: +%d аммо!", p); }
		return
	}
	// ЧЕЛОВЕК
	if (roll <= 35)       { new p = random_num(3, 6); zp_ammopacks_set(id, zp_ammopacks_get(id) + p); client_print(id, print_chat, "[Дар] %s нашёл коробку: +%d аммо!", name, p); }
	else if (roll <= 60)  { new m = random_num(4, 10) * 100; cs_set_user_money(id, min(cs_get_user_money(id) + m, 16000)); client_print(id, print_chat, "[Дар] %s нашёл коробку: +$%d!", name, m); }
	else if (roll <= 75)  { StartSpeed(id, 1.35, 8.0); client_print(id, print_chat, "[Дар] Адреналин! Ты быстрее на 8 секунд."); }
	else if (roll <= 85)  { set_user_health(id, min(get_user_health(id) + 40, 150)); client_print(id, print_chat, "[Дар] Аптечка: +40 HP (до 150)."); }
	else if (roll <= 95)
	{
		g_GiftClass[id] = random_num(GIFT_BERSERK, GIFT_GHOST)
		g_GiftRounds[id] = 1
		set_task(0.1, "task_apply", id + TASK_APPLY)
		client_print(id, print_chat, "[Дар] ПОДАРОЧНЫЙ КЛАСС на раунд: %s!", g_GiftNames[g_GiftClass[id]])
	}
	else
	{
		GrantTrial(id, ADMIN_LEVEL_A, 15)
	}
}

StartSpeed(id, Float:mult, Float:secs)
{
	cs_set_player_maxspeed(id, mult, true)
	remove_task(id + TASK_APPLY + 600)
	set_task(secs, "task_speed_reset", id + TASK_APPLY + 600)
}

public task_speed_reset(taskid)
{
	new id = taskid - TASK_APPLY - 600
	if (is_user_connected(id)) cs_reset_player_maxspeed(id)
}

public task_gravity_reset(taskid)
{
	new id = taskid - TASK_APPLY - 500
	if (is_user_alive(id)) set_user_gravity(id, 1.0)
}

// Дроп с убитого зомби
public fw_BoxKilled_Post(victim, attacker, shouldgib)
{
	if (zp_gamemodes_get_current() == ZP_NO_GAME_MODE || !zp_core_is_zombie(victim))
		return
	if (attacker == victim || !is_user_connected(attacker) || zp_core_is_zombie(attacker))
		return
	if (random_num(1, 100) > get_pcvar_num(cvar_zloot))
		return
	new Float:org[3]
	pev(victim, pev_origin, org)
	org[2] -= 30.0
	SpawnBox(1, org)
}

/*---------------- Пробные привилегии (низший уровень, никогда не высший) ----------------*/
GrantTrial(id, flag, minutes)
{
	if (get_user_flags(id) & flag)
	{
		// у игрока уже есть такая привилегия - вместо неё даём бонус аммо
		zp_ammopacks_set(id, zp_ammopacks_get(id) + 5)
		client_print(id, print_chat, "[Дар] Редкий подарок (пробная привилегия), но она у тебя уже есть: +5 аммо.")
		return
	}
	set_user_flags(id, flag)
	g_TrialFlag[id] = flag
	g_TrialEnd[id] = get_systime() + minutes * 60
	remove_task(id + TASK_TRIAL)
	set_task(20.0, "task_trial_check", id + TASK_TRIAL, _, _, "b")
	client_print(id, print_chat, "[Дар] РЕДКИЙ ПОДАРОК: пробная привилегия на %d минут! Открой меню (M) -> 8 -> Перки.", minutes)
}

public task_trial_check(taskid)
{
	new id = ID_TRIAL
	if (!is_user_connected(id)) { remove_task(taskid); return; }
	if (get_systime() >= g_TrialEnd[id])
	{
		remove_user_flags(id, g_TrialFlag[id])
		g_TrialFlag[id] = 0
		remove_task(taskid)
		client_print(id, print_chat, "[Дар] Пробная привилегия закончилась. Понравилось? Спроси у владельца про постоянную!")
	}
}

public cmd_spawnbox(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED
	new Float:org[3]
	pev(id, pev_origin, org)
	org[0] += 60.0
	org[2] -= 20.0
	SpawnBox(0, org)
	console_print(id, "[ZPRU] Коробка создана рядом с тобой. Всего коробок: %d", CountBoxes())
	if (zp_gamemodes_get_current() == ZP_NO_GAME_MODE)
		console_print(id, "[ZPRU] Внимание: раунд ещё не начался, подбор включается со старта режима.")
	return PLUGIN_HANDLED
}

public cmd_trial(id, level, cid)
{
	if (!cmd_access(id, level, cid, 4))
		return PLUGIN_HANDLED
	new arg[32], tier[8], mins[8]
	read_argv(1, arg, charsmax(arg)); read_argv(2, tier, charsmax(tier)); read_argv(3, mins, charsmax(mins))
	new target = cmd_target(id, arg, CMDTARGET_ALLOW_SELF)
	if (!target) return PLUGIN_HANDLED
	new t = str_to_num(tier)
	// Только низшие уровни: 1 = Мародёр (m), 2 = Пепельный князь (o). Высший и владелец через пробы недоступны.
	GrantTrial(target, (t >= 2) ? ADMIN_LEVEL_C : ADMIN_LEVEL_A, max(1, str_to_num(mins)))
	return PLUGIN_HANDLED
}
