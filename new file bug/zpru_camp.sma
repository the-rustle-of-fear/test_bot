/*================================================================================
	[ZPRU] «Алтари и Кемпер-Радар»  (борьба с кемперами + награда за движение)
	--------------------------------------------------------------------
	1) АЛТАРИ - светящиеся точки на карте. Люди, стоящие рядом, получают
	   патроны-аммо. Каждый алтарь "выгорает" через несколько тактов и
	   переезжает в другое место - сидеть на одном месте весь раунд невыгодно.
	   Точки хранятся в configs/zpru_points/<карта>.ini
	   Если файла нет, берутся позиции спавнов (работает на ЛЮБОЙ карте).
	2) КЕМПЕР-РАДАР - если человек почти не двигается ~30 сек, он начинает
	   светиться оранжевым (зомби видят его издалека), перестаёт получать
	   награды, а после ~60 сек теряет по чуть-чуть HP (не убивает).
	3) МАРАФОН - за пройденное расстояние: +аммо и +деньги.

	Админ-команды (нужен флаг "l" - только владелец):
	  zpru_addpoint   - добавить точку алтаря там, где стоишь
	  zpru_delpoint   - удалить ближайшую точку (до 250 юнитов)
	  zpru_points     - показать список и подсветить точки
================================================================================*/

#include <amxmodx>
#include <amxmisc>
#include <fun>
#include <cstrike>
#include <fakemeta>
#include <zp50_core>
#include <zp50_gamemodes>
#include <zp50_ammopacks>

#define PLUGIN_NAME		"[ZPRU] Altars + Camper Radar"
#define PLUGIN_VER		"1.0"

#define MAX_POINTS		64
#define MAX_ALTARS		2

#define TASK_ALTAR		5100
#define TASK_SCAN		5200

new Float:g_Points[MAX_POINTS][3]
new g_PointCount
new bool:g_AutoSpawnPoints		// true = точки взяты из спавнов (файла нет)
new g_Altar[MAX_ALTARS]			// индекс точки, -1 = нет
new g_AltarTicks[MAX_ALTARS]

new g_AltarPacksRound[33]		// сколько аммо игрок получил с алтарей за раунд
new g_MarathonRound[33]			// сколько награды за марафон получено за раунд
new Float:g_LastPos[33][3]
new Float:g_Dist[33]
new g_StillTime[33]
new bool:g_Camper[33]

new g_SprWhite, g_SprFlare
new g_AltarExt[MAX_ALTARS]
new cvar_zombie_hp, cvar_ext
new g_MaxPlayers
new g_HudSync
new g_PointFile[128]

new cvar_radius, cvar_period, cvar_max_ticks, cvar_pack_per_tick, cvar_pack_cap
new cvar_still_radius, cvar_camper_sec, cvar_drain_sec, cvar_drain_hp
new cvar_marathon_units, cvar_marathon_pack, cvar_marathon_money, cvar_marathon_cap

public plugin_precache()
{
	// Только стандартные ресурсы игры - ничего докачивать не нужно
	g_SprWhite = precache_model("sprites/ledglow.spr")		// луч/кольцо (спрайт из cstrike)
	g_SprFlare = precache_model("sprites/3dmflaora.spr")	// "огонь" в центре алтаря (спрайт из cstrike)
	precache_sound("ambience/chimes.wav")
}

public plugin_init()
{
	register_plugin(PLUGIN_NAME, PLUGIN_VER, "ZPRU")

	cvar_radius         = register_cvar("zpru_altar_radius", "140")
	cvar_period         = register_cvar("zpru_altar_period", "3.0")      // такт алтаря, сек
	cvar_max_ticks      = register_cvar("zpru_altar_ticks", "7")         // тактов до переезда
	cvar_pack_per_tick  = register_cvar("zpru_altar_packs", "1")         // аммо за такт
	cvar_pack_cap       = register_cvar("zpru_altar_cap", "18")          // лимит с алтарей за раунд
	cvar_still_radius   = register_cvar("zpru_camp_radius", "90")        // "стоит на месте" если ушёл меньше
	cvar_camper_sec     = register_cvar("zpru_camp_seconds", "30")       // сек до метки кемпера
	cvar_drain_sec      = register_cvar("zpru_camp_drain_seconds", "60") // сек до потери HP
	cvar_drain_hp       = register_cvar("zpru_camp_drain_hp", "2")       // HP за 5 сек (0 = выкл)
	cvar_marathon_units = register_cvar("zpru_marathon_units", "2000")   // юнитов на награду
	cvar_marathon_pack  = register_cvar("zpru_marathon_packs", "1")
	cvar_marathon_money = register_cvar("zpru_marathon_money", "120")
	cvar_marathon_cap   = register_cvar("zpru_marathon_cap", "10")       // наград за раунд

	register_concmd("zpru_addpoint", "cmd_addpoint", ADMIN_RCON, "- добавить точку алтаря")
	register_concmd("zpru_delpoint", "cmd_delpoint", ADMIN_RCON, "- удалить ближайшую точку")
	register_concmd("zpru_points", "cmd_points", ADMIN_RCON, "- показать точки")
	register_concmd("zpru_altar_debug", "cmd_altar_debug", ADMIN_RCON, "- где алтари и сколько до них")

	g_MaxPlayers = get_maxplayers()
	g_HudSync = CreateHudSyncObj()
	g_Altar[0] = g_Altar[1] = -1
}

public plugin_cfg()
{
	LoadPoints()
	// Раз в 5 секунд проверяем движение людей
	set_task(5.0, "task_scan", TASK_SCAN, _, _, "b")
}

/*================ Загрузка/сохранение точек ================*/
LoadPoints()
{
	new cfgdir[96], map[32], dir[112]
	get_localinfo("amxx_configsdir", cfgdir, charsmax(cfgdir))
	get_mapname(map, charsmax(map))
	formatex(dir, charsmax(dir), "%s/zpru_points", cfgdir)
	if (!dir_exists(dir))
		mkdir(dir)
	formatex(g_PointFile, charsmax(g_PointFile), "%s/%s.ini", dir, map)

	g_PointCount = 0
	g_AutoSpawnPoints = false
	new f = fopen(g_PointFile, "rt")
	if (f)
	{
		new line[96], sx[16], sy[16], sz[16]
		while (!feof(f) && g_PointCount < MAX_POINTS)
		{
			fgets(f, line, charsmax(line))
			trim(line)
			if (!line[0] || line[0] == ';' || line[0] == '/')
				continue
			parse(line, sx, charsmax(sx), sy, charsmax(sy), sz, charsmax(sz))
			g_Points[g_PointCount][0] = str_to_float(sx)
			g_Points[g_PointCount][1] = str_to_float(sy)
			g_Points[g_PointCount][2] = str_to_float(sz)
			g_PointCount++
		}
		fclose(f)
	}

	// Файла нет - автоматически берём позиции спавнов
	if (g_PointCount == 0)
	{
		g_AutoSpawnPoints = true
		new ent = -1, Float:org[3]
		while ((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", "info_player_deathmatch")) > 0 && g_PointCount < MAX_POINTS)
		{
			pev(ent, pev_origin, org)
			g_Points[g_PointCount][0] = org[0]
			g_Points[g_PointCount][1] = org[1]
			g_Points[g_PointCount][2] = org[2]
			g_PointCount++
		}
		ent = -1
		while ((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", "info_player_start")) > 0 && g_PointCount < MAX_POINTS)
		{
			pev(ent, pev_origin, org)
			g_Points[g_PointCount][0] = org[0]
			g_Points[g_PointCount][1] = org[1]
			g_Points[g_PointCount][2] = org[2]
			g_PointCount++
		}
	}
}

SavePoints()
{
	new f = fopen(g_PointFile, "wt")
	if (!f)
		return
	fputs(f, "; Точки алтарей: x y z (по одной в строке)^n")
	for (new i = 0; i < g_PointCount; i++)
		fprintf(f, "%.1f %.1f %.1f^n", g_Points[i][0], g_Points[i][1], g_Points[i][2])
	fclose(f)
}

/*================ Админ-команды ================*/
public cmd_addpoint(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED
	if (g_PointCount >= MAX_POINTS)
	{
		console_print(id, "[ZPRU] Достигнут лимит точек (%d)", MAX_POINTS)
		return PLUGIN_HANDLED
	}
	new Float:org[3]
	pev(id, pev_origin, org)
	// Первая ручная точка отменяет автоточки из спавнов - файл начинается с нуля
	if (g_AutoSpawnPoints)
	{
		g_PointCount = 0
		g_AutoSpawnPoints = false
	}
	g_Points[g_PointCount][0] = org[0]
	g_Points[g_PointCount][1] = org[1]
	g_Points[g_PointCount][2] = org[2]
	g_PointCount++
	SavePoints()
	console_print(id, "[ZPRU] Точка #%d сохранена (%.0f %.0f %.0f)", g_PointCount, org[0], org[1], org[2])
	return PLUGIN_HANDLED
}

public cmd_delpoint(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED
	new Float:org[3], best = -1, Float:bestd = 250.0, Float:d
	pev(id, pev_origin, org)
	for (new i = 0; i < g_PointCount; i++)
	{
		d = get_distance_f(org, g_Points[i])
		if (d < bestd) { bestd = d; best = i; }
	}
	if (best == -1)
	{
		console_print(id, "[ZPRU] Рядом (250 юн.) нет точек")
		return PLUGIN_HANDLED
	}
	for (new i = best; i < g_PointCount - 1; i++)
		g_Points[i] = g_Points[i + 1]
	g_PointCount--
	SavePoints()
	console_print(id, "[ZPRU] Точка удалена, осталось: %d", g_PointCount)
	return PLUGIN_HANDLED
}

public cmd_points(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED
	console_print(id, "[ZPRU] Точек на карте: %d (файл: %s)", g_PointCount, g_PointFile)
	for (new i = 0; i < g_PointCount; i++)
	{
		console_print(id, " #%d: %.0f %.0f %.0f", i + 1, g_Points[i][0], g_Points[i][1], g_Points[i][2])
		DrawCenter(g_Points[i])
	}
	return PLUGIN_HANDLED
}

public cmd_altar_debug(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1))
		return PLUGIN_HANDLED
	new Float:org[3]
	pev(id, pev_origin, org)
	console_print(id, "[ZPRU] режим=%d точек=%d радиус=%.0f", zp_gamemodes_get_current(), g_PointCount, get_pcvar_float(cvar_radius))
	for (new a = 0; a < MAX_ALTARS; a++)
	{
		if (g_Altar[a] < 0) { console_print(id, " алтарь %d: нет", a); continue; }
		new Float:dx = org[0] - g_Points[g_Altar[a]][0], Float:dy = org[1] - g_Points[g_Altar[a]][1]
		console_print(id, " алтарь %d: точка #%d, до тебя по XY %.0f, по высоте %.0f, тактов %d, внутри=%d",
			a, g_Altar[a] + 1, floatsqroot(dx * dx + dy * dy), org[2] - g_Points[g_Altar[a]][2], g_AltarTicks[a],
			InAltar(org, g_Points[g_Altar[a]], get_pcvar_float(cvar_radius)) ? 1 : 0)
	}
	return PLUGIN_HANDLED
}

/*================ Раунд / алтари ================*/
public zp_fw_gamemodes_start()
{
	for (new id = 1; id <= g_MaxPlayers; id++)
	{
		g_AltarPacksRound[id] = 0
		g_MarathonRound[id] = 0
		g_Dist[id] = 0.0
		g_StillTime[id] = 0
		ResetCamper(id)
		if (is_user_alive(id))
			pev(id, pev_origin, g_LastPos[id])
	}
	remove_task(TASK_ALTAR)
	if (g_PointCount < 2)
		return
	g_Altar[0] = g_Altar[1] = -1
	for (new a = 0; a < MAX_ALTARS && a < g_PointCount; a++)
	{
		g_Altar[a] = PickFreePoint()
		g_AltarTicks[a] = 0
	}
	set_task(get_pcvar_float(cvar_period), "task_altar", TASK_ALTAR, _, _, "b")
	set_hudmessage(255, 220, 0, -1.0, 0.25, 0, 0.0, 5.0, 1.0, 1.0, -1)
	ShowSyncHudMsg(0, g_HudSync, "На карте вспыхнули АЛТАРИ!^nСтой рядом - получай аммо. Не сиди на месте!")
}

public zp_fw_gamemodes_end()
{
	remove_task(TASK_ALTAR)
	g_Altar[0] = g_Altar[1] = -1
	for (new id = 1; id <= g_MaxPlayers; id++)
		ResetCamper(id)
}

PickFreePoint()
{
	new tries, idx
	while (tries < 30)
	{
		tries++
		idx = random_num(0, g_PointCount - 1)
		// не совпадает с другим алтарём и с собственным прошлым местом
		new bool:ok = true
		for (new a = 0; a < MAX_ALTARS; a++)
			if (g_Altar[a] == idx) ok = false
		if (ok) return idx
	}
	return random_num(0, g_PointCount - 1)
}

public task_altar()
{
	if (zp_gamemodes_get_current() == ZP_NO_GAME_MODE)
		return

	new Float:radius = get_pcvar_float(cvar_radius)
	new Float:org[3]
	new bool:inside[33]
	for (new a = 0; a < MAX_ALTARS; a++)
	{
		if (g_Altar[a] < 0)
			continue
		DrawCenter(g_Points[g_Altar[a]])
		DrawRing(g_Points[g_Altar[a]], radius)
		new bool:anyone = false

		for (new id = 1; id <= g_MaxPlayers; id++)
		{
			if (!is_user_alive(id))
				continue
			pev(id, pev_origin, org)
			if (!InAltar(org, g_Points[g_Altar[a]], radius))
				continue
			inside[id] = true
			anyone = true
			if (g_Camper[id] || g_AltarPacksRound[id] >= get_pcvar_num(cvar_pack_cap))
				continue
			new add = get_pcvar_num(cvar_pack_per_tick)
			zp_ammopacks_set(id, zp_ammopacks_get(id) + add)
			g_AltarPacksRound[id] += add
			if (zp_core_is_zombie(id))
			{
				// зомби тоже получают награду: лечение (потолок 3000)
				set_user_health(id, min(get_user_health(id) + get_pcvar_num(cvar_zombie_hp), 3000))
				client_print(id, print_center, "Алтарь: +%d аммо, +%d HP", add, get_pcvar_num(cvar_zombie_hp))
			}
			else
				client_print(id, print_center, "Алтарь: +%d аммо (%d/%d)", add, g_AltarPacksRound[id], get_pcvar_num(cvar_pack_cap))
		}

		g_AltarTicks[a]++
		if (g_AltarTicks[a] >= get_pcvar_num(cvar_max_ticks))
		{
			// Пока на алтаре кто-то стоит (бой за точку) - не переезжаем, но не бесконечно
			if (anyone && g_AltarExt[a] < get_pcvar_num(cvar_ext))
			{
				g_AltarExt[a]++
				continue
			}
			new old = g_Altar[a]
			g_Altar[a] = -1
			new nidx = PickFreePoint()
			if (nidx == old && g_PointCount > 2)
				nidx = (nidx + 1) % g_PointCount
			g_Altar[a] = nidx
			g_AltarTicks[a] = 0
			g_AltarExt[a] = 0
			emit_sound(0, CHAN_AUTO, "ambience/chimes.wav", 0.6, ATTN_NONE, 0, PITCH_NORM)
			client_print(0, print_chat, "[Алтарь] Свет погас здесь и вспыхнул в другом месте карты!")
		}
	}
	// Подсказка направления (работает сквозь стены): для тех, кто НЕ на алтаре
	for (new id = 1; id <= g_MaxPlayers; id++)
		if (is_user_alive(id) && !inside[id] && !is_user_bot(id))
			ShowAltarHint(id)
}

ShowAltarHint(id)
{
	new Float:org[3], Float:ang[3], Float:best = 99999.0, bi = -1, Float:d
	pev(id, pev_origin, org)
	pev(id, pev_v_angle, ang)
	for (new a = 0; a < MAX_ALTARS; a++)
	{
		if (g_Altar[a] < 0) continue
		d = get_distance_f(org, g_Points[g_Altar[a]])
		if (d < best) { best = d; bi = a; }
	}
	if (bi < 0) return
	new Float:dx = g_Points[g_Altar[bi]][0] - org[0], Float:dy = g_Points[g_Altar[bi]][1] - org[1]
	new Float:yaw = floatatan2(dy, dx, radian) * 57.29578
	new Float:diff = yaw - ang[1]
	while (diff > 180.0) diff -= 360.0
	while (diff < -180.0) diff += 360.0
	new dir[16]
	if (diff > -45.0 && diff < 45.0) copy(dir, charsmax(dir), "впереди")
	else if (diff >= 45.0 && diff <= 135.0) copy(dir, charsmax(dir), "слева")
	else if (diff <= -45.0 && diff >= -135.0) copy(dir, charsmax(dir), "справа")
	else copy(dir, charsmax(dir), "сзади")
	set_hudmessage(240, 200, 90, -1.0, 0.78, 0, 0.0, 3.1, 0.0, 0.0, -1)
	ShowSyncHudMsg(id, g_HudSync, "Алтарь: %s, %d м", dir, floatround(best * 0.0254))
}

/*================ Кемпер-радар и марафон ================*/
public task_scan()
{
	if (zp_gamemodes_get_current() == ZP_NO_GAME_MODE)
		return

	new Float:org[3], Float:moved
	for (new id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_alive(id) || zp_core_is_zombie(id))
		{
			if (g_Camper[id]) ResetCamper(id)
			continue
		}
		pev(id, pev_origin, org)
		// Человек стоит НА АЛТАРЕ - это не кемпинг (алтарь сам заставляет стоять), счётчик сбрасываем
		if (IsInAnyAltar(org))
		{
			g_StillTime[id] = 0
			g_LastPos[id][0] = org[0]
			g_LastPos[id][1] = org[1]
			g_LastPos[id][2] = org[2]
			if (g_Camper[id]) ResetCamper(id)
			continue
		}
		// считаем только горизонтальное смещение
		moved = floatsqroot((org[0] - g_LastPos[id][0]) * (org[0] - g_LastPos[id][0]) + (org[1] - g_LastPos[id][1]) * (org[1] - g_LastPos[id][1]))
		g_LastPos[id][0] = org[0]
		g_LastPos[id][1] = org[1]
		g_LastPos[id][2] = org[2]

		if (moved < get_pcvar_float(cvar_still_radius))
		{
			g_StillTime[id] += 5
			if (g_StillTime[id] >= get_pcvar_num(cvar_camper_sec) && !g_Camper[id])
			{
				g_Camper[id] = true
				set_user_rendering(id, kRenderFxGlowShell, 255, 110, 0, kRenderNormal, 18)
				client_print(id, print_chat, "[Радар] Ты засиделся! Зомби чуют тебя, награды отключены. Двигайся!")
			}
			if (g_Camper[id] && g_StillTime[id] >= get_pcvar_num(cvar_drain_sec))
			{
				new hp = get_user_health(id), drain = get_pcvar_num(cvar_drain_hp)
				if (drain > 0 && hp > 15)
					set_user_health(id, hp - drain)
			}
		}
		else
		{
			g_StillTime[id] = 0
			if (g_Camper[id])
			{
				ResetCamper(id)
				client_print(id, print_chat, "[Радар] Молодец, ты снова в движении. Метка снята.")
			}
			// Марафон: учитываем дистанцию, отсекая телепорты (> 1500 за 5 сек)
			if (moved < 1500.0)
			{
				g_Dist[id] += moved
				if (g_Dist[id] >= get_pcvar_float(cvar_marathon_units) && g_MarathonRound[id] < get_pcvar_num(cvar_marathon_cap))
				{
					g_Dist[id] -= get_pcvar_float(cvar_marathon_units)
					g_MarathonRound[id]++
					new packs = get_pcvar_num(cvar_marathon_pack), money = get_pcvar_num(cvar_marathon_money)
					zp_ammopacks_set(id, zp_ammopacks_get(id) + packs)
					cs_set_user_money(id, min(cs_get_user_money(id) + money, 16000))
					client_print(id, print_chat, "[Марафон] +%d аммо и +$%d за движение!", packs, money)
				}
			}
		}
	}
}

// Внутри алтаря: расстояние по плоскости XY <= радиус и разница высот не больше 160 юнитов
// (спавн-точки бывают на другой высоте, чем стоят ноги игрока - из-за этого награда раньше не шла)
bool:InAltar(const Float:org[3], const Float:pt[3], Float:radius)
{
	new Float:dx = org[0] - pt[0], Float:dy = org[1] - pt[1], Float:dz = org[2] - pt[2]
	if (dz < 0.0) dz = -dz
	return (dz <= 160.0 && (dx * dx + dy * dy) <= radius * radius)
}

bool:IsInAnyAltar(const Float:org[3])
{
	new Float:radius = get_pcvar_float(cvar_radius)
	for (new a = 0; a < MAX_ALTARS; a++)
		if (g_Altar[a] >= 0 && InAltar(org, g_Points[g_Altar[a]], radius))
			return true
	return false
}

ResetCamper(id)
{
	if (g_Camper[id] && is_user_connected(id))
		set_user_rendering(id, kRenderFxNone, 0, 0, 0, kRenderNormal, 0)
	g_Camper[id] = false
	g_StillTime[id] = 0
}

public client_disconnected(id)
{
	g_Camper[id] = false
	g_StillTime[id] = 0
	g_Dist[id] = 0.0
	g_AltarPacksRound[id] = 0
	g_MarathonRound[id] = 0
}

public zp_fw_core_infect_post(id, attacker)
{
	if (g_Camper[id])
		ResetCamper(id)
}

/*================ Эффекты (стандартные спрайты) ================*/
// Центр алтаря: большой мерцающий спрайт (вместо тонкого луча-молнии)
DrawCenter(const Float:pos[3])
{
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
	write_byte(TE_SPRITE)
	engfunc(EngFunc_WriteCoord, pos[0])
	engfunc(EngFunc_WriteCoord, pos[1])
	engfunc(EngFunc_WriteCoord, pos[2] + 30.0)
	write_short(g_SprFlare)
	write_byte(14)		// масштаб x0.1 = 1.4
	write_byte(200)		// яркость
	message_end()
}

DrawRing(const Float:pos[3], Float:radius)
{
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
	write_byte(TE_BEAMCYLINDER)
	engfunc(EngFunc_WriteCoord, pos[0])
	engfunc(EngFunc_WriteCoord, pos[1])
	engfunc(EngFunc_WriteCoord, pos[2] - 10.0)
	engfunc(EngFunc_WriteCoord, pos[0])
	engfunc(EngFunc_WriteCoord, pos[1])
	engfunc(EngFunc_WriteCoord, pos[2] - 10.0 + radius)
	write_short(g_SprWhite)
	write_byte(0)
	write_byte(0)
	write_byte(8)
	write_byte(10)
	write_byte(0)
	write_byte(255)
	write_byte(200)
	write_byte(40)
	write_byte(190)
	write_byte(0)
	message_end()
}
