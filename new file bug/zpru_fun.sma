/*================================================================================
	[ZPRU] «Перки» для привилегий: салюты, шутки и светящийся хвост
	--------------------------------------------------------------------
	Только ВЕСЁЛЫЕ и безопасные штуки - никакого влияния на силу в бою.
	Всё сделано из СТАНДАРТНЫХ спрайтов и звуков CS (докачивать ничего не нужно).

	Доступ: метки m / n / o в users.ini (Мародёр / Комендант / Пепельный князь).
	Команда в чате: /perks

	  1. САЛЮТ     - фейерверк в точке, куда смотришь (3 вида)
	  2. ШУТКИ     - мигание света, шёпот во тьме, ложная тревога
	  3. ХВОСТ     - цветной след за человеком (цвет зависит от привилегии)
================================================================================*/

#include <amxmodx>
#include <amxmisc>
#include <fakemeta>
#include <engine>
#include <zp50_core>
#include <fun>
#include <zp50_gamemodes>

#define PLUGIN_NAME		"[ZPRU] Perks: fireworks + jokes + trail"
#define PLUGIN_VER		"1.0"

#define PERK_FLAGS		(ADMIN_LEVEL_A | ADMIN_LEVEL_B | ADMIN_LEVEL_C)

#define TASK_BURST		9100
#define TASK_FLICKER	9200
#define TASK_TRAIL		9300
#define TASK_PERKHP_DUMMY	9701
#define ID_TRAIL		(taskid - TASK_TRAIL)

new g_SprWhite, g_SprBeam
new g_SalutReady[33]			// get_gametime, когда снова можно запускать
new Float:g_JokeReady
new bool:g_TrailOff[33]
new g_FlickerLeft
new g_HudSync
new cvar_salut_cd, cvar_joke_cd, cvar_dash_cd, cvar_dj_max
new g_Jumps[33]
new Float:g_DashReady[33]
new bool:g_HasPerk[33], g_TierOf[33]

public plugin_precache()
{
	g_SprWhite = precache_model("sprites/ledglow.spr")
	g_SprBeam = precache_model("sprites/ledglow.spr")
	precache_sound("weapons/sg_explode.wav")
	precache_sound("ambience/wolfhowl01.wav")
	precache_sound("ambience/wolfhowl02.wav")
}

public plugin_init()
{
	register_plugin(PLUGIN_NAME, PLUGIN_VER, "ZPRU")
	cvar_salut_cd = register_cvar("zpru_salut_cooldown", "25")
	cvar_joke_cd  = register_cvar("zpru_joke_cooldown", "60")
	cvar_dash_cd  = register_cvar("zpru_dash_cooldown", "12")      // перезарядка рывка, сек
	cvar_dj_max   = register_cvar("zpru_double_jumps", "1")         // сколько ДОП. прыжков в воздухе у привилегированных
	register_clcmd("zpru_dash", "cmd_dash")
	register_forward(FM_PlayerPreThink, "fw_PreThink")
	register_clcmd("zpru_perks", "cmd_perks")             // из меню на M
	register_clcmd("say /perks", "cmd_perks")
	register_clcmd("say /salut", "cmd_salut_menu")
	register_clcmd("say /trail", "cmd_trail")
	g_HudSync = CreateHudSyncObj()
}

HasPerks(id)
{
	return (get_user_flags(id) & PERK_FLAGS) ? true : false
}

/*================ Меню ================*/
// Уровень привилегии: 0 - нет, 1 - Мародёр / Комендант, 2 - Пепельный князь
GetTier(id)
{
	new f = get_user_flags(id)
	if (f & ADMIN_LEVEL_C) return 2
	if (f & (ADMIN_LEVEL_A | ADMIN_LEVEL_B)) return 1
	return 0
}

public cmd_perks(id)
{
	new tier = GetTier(id)
	if (!tier)
	{
		client_print(id, print_chat, "[Перки] Привилегии дают: двойной прыжок, салюты, шутки, хвост, бонус HP; старшая - ещё и рывок. Спроси у владельца!")
		return PLUGIN_HANDLED
	}
	new title[64]
	formatex(title, charsmax(title), "\r[\y%s\r] \wПерки", tier == 2 ? "ПЕПЕЛЬНЫЙ КНЯЗЬ" : "МАРОДЁР")
	new menu = menu_create(title, "perks_handler")
	menu_additem(menu, "\wСалют", "1")
	menu_additem(menu, "\wШутки \d(видят все)", "2")
	menu_additem(menu, g_TrailOff[id] ? "\wХвост: \rвыключен" : "\wХвост: \yвключен", "3")
	menu_additem(menu, "\wДвойной прыжок \y(всегда включён: нажми прыжок в воздухе)", "4")
	if (tier >= 2)
		menu_additem(menu, "\wРывок вперёд \y(клавиша V)", "5")
	else
		menu_additem(menu, "\dРывок вперёд \r(только Пепельный князь)", "5")
	menu_additem(menu, "\wЧто даёт моя привилегия", "6")
	menu_setprop(menu, MPROP_EXITNAME, "Выход")
	menu_setprop(menu, MPROP_BACKNAME, "Назад")
	menu_setprop(menu, MPROP_NEXTNAME, "Далее")
	menu_display(id, menu, 0)
	return PLUGIN_HANDLED
}

public perks_handler(id, menu, item)
{
	menu_destroy(menu)
	if (item == MENU_EXIT) return PLUGIN_HANDLED
	switch (item)
	{
		case 0: cmd_salut_menu(id)
		case 1: show_joke_menu(id)
		case 2: cmd_trail(id)
		case 3: client_print(id, print_chat, "[Перки] Двойной прыжок: нажми прыжок ещё раз в воздухе (доп. прыжков: %d).", get_pcvar_num(cvar_dj_max))
		case 4: cmd_dash(id)
		case 5:
		{
			if (GetTier(id) >= 2)
			{
				client_print(id, print_chat, "[Пепельный князь] +20 HP в начале раунда, двойной прыжок, рывок (V), салюты, шутки, хвост, +25%% опыта, +50%% подарка.")
			}
			else
				client_print(id, print_chat, "[Мародёр] +10 HP в начале раунда, двойной прыжок, салюты, шутки, хвост, +10%% опыта, +25%% подарка.")
		}
	}
	return PLUGIN_HANDLED
}

// Рывок вперёд (только Пепельный князь)
public cmd_dash(id)
{
	if (GetTier(id) < 2)
	{
		client_print(id, print_chat, "[Перки] Рывок доступен привилегии «Пепельный князь».")
		return PLUGIN_HANDLED
	}
	if (!is_user_alive(id)) return PLUGIN_HANDLED
	new Float:now = get_gametime()
	if (now < g_DashReady[id])
	{
		client_print(id, print_center, "Рывок перезаряжается: %d сек", floatround(g_DashReady[id] - now, floatround_ceil))
		return PLUGIN_HANDLED
	}
	g_DashReady[id] = now + float(get_pcvar_num(cvar_dash_cd))
	new Float:ang[3], Float:fwd[3], Float:vel[3]
	pev(id, pev_v_angle, ang)
	engfunc(EngFunc_MakeVectors, ang)
	global_get(glb_v_forward, fwd)
	vel[0] = fwd[0] * 700.0
	vel[1] = fwd[1] * 700.0
	vel[2] = 140.0
	set_pev(id, pev_velocity, vel)
	return PLUGIN_HANDLED
}

// Двойной прыжок: нажатие прыжка в воздухе даёт ещё один толчок вверх
public fw_PreThink(id)
{
	if (!g_HasPerk[id] || !is_user_alive(id))
		return FMRES_IGNORED
	new buttons = pev(id, pev_button), oldb = pev(id, pev_oldbuttons), flags = pev(id, pev_flags)
	if (flags & FL_ONGROUND)
	{
		g_Jumps[id] = 0
		return FMRES_IGNORED
	}
	if ((buttons & IN_JUMP) && !(oldb & IN_JUMP) && g_Jumps[id] < get_pcvar_num(cvar_dj_max))
	{
		new Float:vel[3]
		pev(id, pev_velocity, vel)
		vel[2] = 280.0
		set_pev(id, pev_velocity, vel)
		g_Jumps[id]++
	}
	return FMRES_IGNORED
}

public cmd_salut_menu(id)
{
	if (!HasPerks(id)) { cmd_perks(id); return PLUGIN_HANDLED; }
	new menu = menu_create("\yСАЛЮТ", "salut_handler")
	menu_additem(menu, "Звёздный дождь", "1")
	menu_additem(menu, "Кольца славы", "2")
	menu_additem(menu, "Конфетти", "3")
	menu_setprop(menu, MPROP_EXITNAME, "Назад")
	menu_setprop(menu, MPROP_BACKNAME, "Назад")
	menu_setprop(menu, MPROP_NEXTNAME, "Далее")
	menu_display(id, menu, 0)
	return PLUGIN_HANDLED
}

public salut_handler(id, menu, item)
{
	menu_destroy(menu)
	if (item == MENU_EXIT || !HasPerks(id)) return PLUGIN_HANDLED
	new Float:now = get_gametime()
	if (now < float(g_SalutReady[id]))
	{
		client_print(id, print_chat, "[Салют] Заряжаем ракеты... ещё %d сек.", floatround(float(g_SalutReady[id]) - now, floatround_ceil))
		return PLUGIN_HANDLED
	}
	g_SalutReady[id] = floatround(now) + get_pcvar_num(cvar_salut_cd)

	new org[3]
	get_user_origin(id, org, 3)		// точка, куда смотрит игрок
	org[2] += 120

	switch (item)
	{
		case 0: for (new i = 0; i < 7; i++) schedule_burst(org, 0, 0.3 * i)
		case 1: for (new i = 0; i < 4; i++) schedule_burst(org, 1, 0.35 * i)
		case 2: for (new i = 0; i < 5; i++) schedule_burst(org, 2, 0.2 * i)
	}
	return PLUGIN_HANDLED
}

schedule_burst(const org[3], type, Float:delay)
{
	new params[4]
	params[0] = org[0]
	params[1] = org[1]
	params[2] = org[2]
	params[3] = type
	set_task(delay + 0.05, "task_burst", TASK_BURST + type, params, 4)
}

public task_burst(params[])
{
	new x = params[0], y = params[1], z = params[2], type = params[3]
	new r = random_num(80, 255), g = random_num(80, 255), b = random_num(80, 255)

	switch (type)
	{
		case 0:
		{
			// Звёздный дождь: искры + вспышка света в случайной точке рядом
			x += random_num(-120, 120)
			y += random_num(-120, 120)
			z += random_num(0, 140)
			message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
			write_byte(TE_PARTICLEBURST)
			write_coord(x)
			write_coord(y)
			write_coord(z)
			write_short(90)
			write_byte(random_num(0, 255))
			write_byte(3)
			message_end()
			message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
			write_byte(TE_DLIGHT)
			write_coord(x)
			write_coord(y)
			write_coord(z)
			write_byte(18)
			write_byte(r)
			write_byte(g)
			write_byte(b)
			write_byte(6)
			write_byte(20)
			message_end()
		}
		case 1:
		{
			// Кольца: расширяющиеся цилиндры разного цвета
			message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
			write_byte(TE_BEAMCYLINDER)
			write_coord(x)
			write_coord(y)
			write_coord(z)
			write_coord(x)
			write_coord(y)
			write_coord(z + 260)
			write_short(g_SprWhite)
			write_byte(0)
			write_byte(0)
			write_byte(10)
			write_byte(14)
			write_byte(0)
			write_byte(r)
			write_byte(g)
			write_byte(b)
			write_byte(220)
			write_byte(0)
			message_end()
		}
		case 2:
		{
			// Конфетти: плотные разноцветные всплески
			x += random_num(-60, 60)
			y += random_num(-60, 60)
			z += random_num(-20, 80)
			message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
			write_byte(TE_PARTICLEBURST)
			write_coord(x)
			write_coord(y)
			write_coord(z)
			write_short(160)
			write_byte(random_num(0, 255))
			write_byte(2)
			message_end()
			message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
			write_byte(TE_SPARKS)
			write_coord(x)
			write_coord(y)
			write_coord(z)
			message_end()
		}
	}
	new Float:orgf[3]
	orgf[0] = float(x)
	orgf[1] = float(y)
	orgf[2] = float(z)
	engfunc(EngFunc_EmitAmbientSound, 0, orgf, "weapons/sg_explode.wav", 0.45, ATTN_NORM, 0, random_num(110, 140))
}

/*================ Шутки ================*/
show_joke_menu(id)
{
	new menu = menu_create("\yШУТКИ \d(слышат и видят все)", "joke_handler")
	menu_additem(menu, "Мигающий свет", "1")
	menu_additem(menu, "Шёпот во тьме", "2")
	menu_additem(menu, "Ложная тревога", "3")
	menu_setprop(menu, MPROP_EXITNAME, "Назад")
	menu_setprop(menu, MPROP_BACKNAME, "Назад")
	menu_setprop(menu, MPROP_NEXTNAME, "Далее")
	menu_display(id, menu, 0)
}

public joke_handler(id, menu, item)
{
	menu_destroy(menu)
	if (item == MENU_EXIT || !HasPerks(id)) return PLUGIN_HANDLED
	new Float:now = get_gametime()
	if (now < g_JokeReady)
	{
		client_print(id, print_chat, "[Шутки] Подожди ещё %d сек - шутить слишком часто невежливо.", floatround(g_JokeReady - now, floatround_ceil))
		return PLUGIN_HANDLED
	}
	g_JokeReady = now + float(get_pcvar_num(cvar_joke_cd))

	new name[32]
	get_user_name(id, name, charsmax(name))
	switch (item)
	{
		case 0:
		{
			g_FlickerLeft = 12
			remove_task(TASK_FLICKER)
			set_task(0.25, "task_flicker", TASK_FLICKER, _, _, "b")
		}
		case 1:
		{
			client_cmd(0, "spk ambience/the_horror1")
			set_hudmessage(150, 0, 0, -1.0, 0.30, 1, 0.0, 4.0, 1.0, 1.0, -1)
			ShowSyncHudMsg(0, g_HudSync, "...Кто-то шепчет в темноте...")
		}
		case 2:
		{
			client_cmd(0, "spk ambience/the_horror3")
			set_hudmessage(255, 40, 40, -1.0, 0.25, 1, 0.0, 5.0, 1.0, 1.0, -1)
			ShowSyncHudMsg(0, g_HudSync, "ВНИМАНИЕ!^nК базе приближается что-то огромное...^n(шутка от %s)", name)
		}
	}
	return PLUGIN_HANDLED
}

public task_flicker()
{
	g_FlickerLeft--
	if (g_FlickerLeft <= 0)
	{
		remove_task(TASK_FLICKER)
		// Возвращаем свет, который задан в ZP (квар zp_lighting)
		new lights[8] = "d"
		new pc = get_cvar_pointer("zp_lighting")
		if (pc) get_pcvar_string(pc, lights, charsmax(lights))
		set_lights(lights)
		return
	}
	set_lights((g_FlickerLeft % 2) ? "b" : "m")
}

/*================ Хвост ================*/
public cmd_trail(id)
{
	if (!HasPerks(id)) { cmd_perks(id); return PLUGIN_HANDLED; }
	g_TrailOff[id] = !g_TrailOff[id]
	if (g_TrailOff[id])
		KillTrail(id)
	else if (is_user_alive(id) && !zp_core_is_zombie(id))
		AttachTrail(id)
	client_print(id, print_chat, "[Перки] Хвост %s.", g_TrailOff[id] ? "выключен" : "включён")
	return PLUGIN_HANDLED
}

public zp_fw_core_cure_post(id, attacker)
{
	g_TierOf[id] = GetTier(id)
	g_HasPerk[id] = g_TierOf[id] > 0
	g_Jumps[id] = 0
	if (g_HasPerk[id])
		set_task(1.2, "task_perk_hp", id + 9700)
	remove_task(id + TASK_TRAIL)
	if (HasPerks(id) && !g_TrailOff[id])
		set_task(1.0, "task_trail", id + TASK_TRAIL)
}

public zp_fw_core_infect_post(id, attacker)
{
	remove_task(id + TASK_TRAIL)
	KillTrail(id)
}

public task_perk_hp(taskid)
{
	new id = taskid - 9700
	if (!is_user_connected(id))
		return
	if (GetTier(id) >= 2)
		client_cmd(id, "bind v zpru_dash")					// рывок на клавишу V
	if (is_user_alive(id) && !zp_core_is_zombie(id))
		set_user_health(id, get_user_health(id) + (GetTier(id) >= 2 ? 20 : 10))
}

public task_trail(taskid)
{
	new id = ID_TRAIL
	if (is_user_alive(id) && !zp_core_is_zombie(id))
		AttachTrail(id)
}

AttachTrail(id)
{
	new r, g, b
	new flags = get_user_flags(id)
	if (flags & ADMIN_LEVEL_C)		{ r = 170; g = 0;   b = 255; }	// Пепельный князь - фиолетовый
	else if (flags & ADMIN_LEVEL_B)	{ r = 0;   g = 200; b = 255; }	// Комендант - голубой
	else							{ r = 255; g = 200; b = 0;   }	// Мародёр - золотой

	KillTrail(id)
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
	write_byte(TE_BEAMFOLLOW)
	write_short(id)
	write_short(g_SprBeam)
	write_byte(20)		// сколько живёт след (2.0 сек)
	write_byte(6)		// толщина
	write_byte(r)
	write_byte(g)
	write_byte(b)
	write_byte(140)
	message_end()
}

KillTrail(id)
{
	message_begin(MSG_BROADCAST, SVC_TEMPENTITY)
	write_byte(TE_KILLBEAM)
	write_short(id)
	message_end()
}

public client_disconnected(id)
{
	remove_task(id + TASK_TRAIL)
	g_TrailOff[id] = false
	g_SalutReady[id] = 0
}
