/*================================================================================
	[ZPRU] Камера от третьего лица: клавиша F3 или консоль/чат: zpru_cam, /cam
	--------------------------------------------------------------------
	Альтернативная камера, которая не требует rpgrocket.mdl.
	Использует кастомную сущность PlayerCamera.
================================================================================*/

#include <amxmodx>
#include <engine>
#include <hamsandwich>

#define PLUGIN_NAME		"[ZPRU] Third person camera"
#define PLUGIN_VER		"1.2"

new bool:g_Cam[33]
new g_CamEntity[33] // Храним ID сущности камеры для каждого игрока
new g_ModelToUse[] = "models/w_usp.mdl" // Модель, которая точно есть на сервере

public plugin_precache()
{
	// Прекешим модель оружия. Она уже есть в стандартном CS 1.6, так что это безопасно.
	precache_model(g_ModelToUse)
}

public plugin_init()
{
	register_plugin(PLUGIN_NAME, PLUGIN_VER, "ZPRU")
	register_clcmd("zpru_cam", "cmd_cam")
	register_clcmd("say /cam", "cmd_cam")
	register_clcmd("say_team /cam", "cmd_cam")
	
	// Регистрируем "Think" функцию для нашей сущности камеры
	register_think("PlayerCamera", "Think_PlayerCamera")
	
	RegisterHam(Ham_Spawn, "player", "fw_Spawn_Post", 1)
	RegisterHam(Ham_Killed, "player", "fw_Killed_Post", 1)
}

public client_putinserver(id)
{
	g_Cam[id] = false
	g_CamEntity[id] = 0
	if (!is_user_bot(id))
		set_task(8.0, "task_bind", id)
}

public task_bind(id)
{
	if (is_user_connected(id))
		client_cmd(id, "bind F3 zpru_cam")
}

public cmd_cam(id)
{
	if (!is_user_alive(id))
	{
		client_print(id, print_chat, "[Камера] Доступна только живым.")
		return PLUGIN_HANDLED
	}
	
	// Если камера уже включена - выключаем
	if (g_Cam[id])
	{
		Remove_Camera(id)
		g_Cam[id] = false
		client_print(id, print_chat, "[Камера] Вид от третьего лица выкл.")
		return PLUGIN_HANDLED
	}
	
	// Включаем камеру
	Create_Camera(id)
	g_Cam[id] = true
	client_print(id, print_chat, "[Камера] Вид от третьего лица ВКЛ.")
	
	return PLUGIN_HANDLED
}

// Создание сущности камеры и привязка к ней
Create_Camera(id)
{
	// Если сущность уже есть, просто привязываем вид к ней
	if (g_CamEntity[id] > 0 && is_valid_ent(g_CamEntity[id]))
	{
		attach_view(id, g_CamEntity[id])
		return
	}
	
	new ent = create_entity("info_target")
	if (!ent) return
	
	entity_set_string(ent, EV_SZ_classname, "PlayerCamera")
	entity_set_model(ent, g_ModelToUse)
	entity_set_int(ent, EV_INT_solid, SOLID_NOT) // Не должно быть коллизий
	entity_set_int(ent, EV_INT_movetype, MOVETYPE_NONE) // Мы сами двигаем её в Think
	entity_set_edict(ent, EV_ENT_owner, id)
	
	// Делаем сущность невидимой
	entity_set_int(ent, EV_INT_rendermode, kRenderTransTexture)
	entity_set_float(ent, EV_FL_renderamt, 0.0)
	
	// Привязываем вид игрока к этой сущности
	attach_view(id, ent)
	
	g_CamEntity[id] = ent
	
	// Запускаем "Think" для обновления позиции
	entity_set_float(ent, EV_FL_nextthink, get_gametime() + 0.01)
}

// Удаление камеры
Remove_Camera(id)
{
	// Возвращаем вид от первого лица
	attach_view(id, id)
	
	if (g_CamEntity[id] > 0 && is_valid_ent(g_CamEntity[id]))
	{
		remove_entity(g_CamEntity[id])
	}
	g_CamEntity[id] = 0
}

// Эта функция вызывается каждый кадр для сущности PlayerCamera
public Think_PlayerCamera(ent)
{
	new id = entity_get_edict(ent, EV_ENT_owner)
	
	// Если игрок умер, вышел или выключил камеру - удаляем сущность
	if (!is_user_alive(id) || !g_Cam[id])
	{
		Remove_Camera(id)
		if (is_user_alive(id)) g_Cam[id] = false
		return
	}
	
	new Float:origin[3], Float:angle[3], Float:vBack[3]
	entity_get_vector(id, EV_VEC_origin, origin)
	entity_get_vector(id, EV_VEC_v_angle, angle)
	
	// Вычисляем позицию сзади игрока
	angle_vector(angle, ANGLEVECTOR_FORWARD, vBack)
	
	origin[2] += 20.0 // Поднимаем камеру чуть выше глаз
	origin[0] -= vBack[0] * 150.0 // Отодвигаем назад на 150 юнитов
	origin[1] -= vBack[1] * 150.0
	origin[2] -= vBack[2] * 150.0
	
	entity_set_origin(ent, origin)
	entity_set_vector(ent, EV_VEC_angles, angle)
	
	// Продолжаем "думать"
	entity_set_float(ent, EV_FL_nextthink, get_gametime() + 0.01)
}

public fw_Spawn_Post(id)
{
	if (g_Cam[id] && is_user_connected(id))
	{
		Remove_Camera(id)
		g_Cam[id] = false
	}
}

public fw_Killed_Post(victim, attacker, shouldgib)
{
	if (g_Cam[victim])
	{
		Remove_Camera(victim)
		g_Cam[victim] = false
	}
}

public client_disconnected(id)
{
	if (g_Cam[id])
		Remove_Camera(id)
	g_Cam[id] = false
}