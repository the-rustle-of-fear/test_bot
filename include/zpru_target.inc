/*
 * ZPRU Target API - пометить игрока как уязвимого для урона от ВСЕХ.
 * Предоставляется: zpru_ff_core.amxx
 */
#if defined _zpru_target_included
	#endinput
#endif
#define _zpru_target_included

#include <amxmodx>

#pragma reqlib zpru_ff_core

/*
 * Пометить игрока как уязвимого.
 * seconds = 0.0 -> до конца раунда
 * seconds > 0.0 -> автоснятие через N секунд
 */
native zpru_target_set(id, Float:seconds = 0.0);

/* Снять метку. */
native zpru_target_remove(id);

/* Проверить, помечен ли игрок. */
native bool:zpru_target_is(id);

/* Снять все метки (например, при рестарте). */
native zpru_target_clear_all();